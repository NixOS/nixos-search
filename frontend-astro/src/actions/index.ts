/**
 * Server actions are the browser→Elasticsearch bridge so credentials never
 * reach the client bundle. Env contract (server-side only):
 *
 *   ES_URL             – default https://search.nixos.org/backend
 *   ES_USERNAME/_PASSWORD – required for the real backend; when absent the
 *                          actions serve the offline fixtures (fixtures.ts)
 *                          so `astro dev` works without credentials.
 *   ES_SCHEMA_VERSION  – default 48 (flake-info/src/elastic.rs schema).
 *   ES_FUNCTIONS_INDEX – optional override; functions otherwise ride the
 *                        merged channel index (carrying no function docs
 *                        until upstream imports them).
 *
 * Query construction lives in src/search/query.ts (Search.elm transcription).
 */
import { defineAction, ActionError } from "astro:actions";
import { z } from "astro/zod";
import { getCollection } from "astro:content";
import {
	DEFAULT_CHANNEL,
	SEARCH_SCHEMA_VERSION,
	buildAutocompleteBody,
	buildSearchBody,
	channelIndex,
	mapSearchResponse,
	scopeTypes,
	type ESResponse,
} from "../search/query";
import { parseFlakeRef } from "../search/flake-ref";
import { fixtureSearch, fixtureAutocomplete, fixtureItem } from "./fixtures";
import type {
	DocumentationEntry,
	FlakeRefFragment,
	FunctionSource,
	PackageSource,
	OptionSource,
	SearchHit,
	SearchScope,
	SearchSort,
	SearchTypeValue,
	AutocompleteHit,
} from "../search/types";

const esUrl = () => process.env.ES_URL ?? "https://search.nixos.org/backend";

const mockBackend = () => !process.env.ES_USERNAME || !process.env.ES_PASSWORD;

/** POST body to {ES_URL}, basic-auth when credentials exist. */
async function esHttpPost(path: string, body: unknown): Promise<ESResponse> {
	const auth = process.env.ES_USERNAME && process.env.ES_PASSWORD ? process.env.ES_USERNAME + ":" + process.env.ES_PASSWORD : undefined;
	const response = await fetch(`${esUrl()}${path}`, {
		method: "POST",
		headers: {
			"Content-Type": "application/json",
			...(auth ? { Authorization: `Basic ${Buffer.from(auth).toString("base64")}` } : {}),
		},
		body: JSON.stringify(body),
	});
	if (!response.ok) {
		const detail = (await response.text()).slice(0, 400);
		throw new ActionError({ code: "BAD_REQUEST", message: `Elasticsearch ${response.status}: ${detail}` });
	}
	// eslint-disable-next-line @typescript-eslint/no-unsafe-return
	return response.json();
}

const channelSchema = z.enum(["26.05", "unstable"]).or(z.string().regex(/^(nixos-)?[0-9]{2}\.[0-9]{2}$|^(unstable|^nixos-)/));
const scopeSchema = z.enum(["all", "package", "option", "function", "documentation"]);

const searchInputSchema = z.object({
	query: z.string().max(256).default(""),
	channel: channelSchema.optional(),
	scope: scopeSchema.optional(),
	sort: z.enum(["best-match", "alphabetically-ascending", "alphabetically-descending"]).optional(),
	repo: z.string().max(256).optional(),
	from: z.number().int().min(0).max(9500).optional(),
	size: z.number().int().min(1).max(100).optional(),
});

const autocompleteInputSchema = searchInputSchema.omit({ from: true, size: true });

const itemInputSchema = z.object({
	name: z.string().min(1).max(256),
	type: z.enum(["package", "app", "option", "home-manager-option", "darwin-option", "function"]),
	/** A flake ref (parsed via src/search/flake-ref.ts) narrowing the source. */
	ref: z.string().max(512).optional(),
	channel: channelSchema.optional(),
});

/** Documentation "index" is built from the content collection's docs glob. */
async function documentationEntries(): Promise<DocumentationEntry[]> {
	const docs = await getCollection("docs");
	return docs.map((entry) => {
		const ref = entry.data.flake_ref;
		return {
			title: typeof entry.data.desc === "string" ? entry.data.desc : entry.id,
			description: entry.data.desc ?? null,
			link: entry.data.link ?? "",
			ref: ref && typeof ref === "object" && "type" in ref ? (ref as unknown as FlakeRefFragment) : undefined,
		};
	});
}

function matchesQuery(text: string, lowerQuery: string): boolean {
	return text.toLowerCase().includes(lowerQuery);
}

function documentationHits(entries: DocumentationEntry[], query: string, repo?: string): SearchHit[] {
	if (!query.trim()) {
		return entries.map((entry) => documentationHit(entry, 1));
	}
	const lower = query.toLowerCase();
	return entries
		.filter((entry) => matchesQuery(entry.title, lower) || (entry.description !== null && matchesQuery(entry.description, lower)))
		.filter((entry) => (repo ? JSON.stringify(entry.ref ?? "").toLowerCase().includes(repo.toLowerCase()) : true))
		.map((entry) => documentationHit(entry, entry.title.toLowerCase().startsWith(lower) ? 6 : 4));
}

function documentationHit(entry: DocumentationEntry, score: number): SearchHit {
	return {
		type: "documentation",
		score,
		doc: {
			type: "documentation",
			doc_title: entry.title,
			doc_description: entry.description,
			doc_link: entry.link,
			doc_flake_ref: entry.ref ?? null,
		},
	};
}

function contentForSort(hit: SearchHit): string {
	return hit.pkg?.attr_name ?? hit.opt?.option_name ?? hit.fn?.function_name ?? hit.doc?.doc_title ?? "";
}

export const server = {
	search: defineAction({
		input: searchInputSchema,
		handler: async (input) => {
			const request = {
				...input,
				channel: input.channel ?? DEFAULT_CHANNEL,
				scope: (input.scope ?? "all") as SearchScope,
			};
			const sort = (input.sort ?? "best-match") as SearchSort;

			if (mockBackend()) {
				const types = scopeTypes(request.scope);
				const base = fixtureSearch(request, types, sort);
				const wantsDocs = !types || types.includes("documentation");
				if (!wantsDocs) return base;
				const entries = await documentationEntries();
				const docs = documentationHits(entries, request.query, request.repo);
				if (docs.length === 0) return base;
				const merged: SearchHit[] = sort === "best-match" ? [...base.hits, ...docs].sort((a, b) => b.score - a.score) : [...base.hits, ...docs].sort((a, b) => contentForSort(a).localeCompare(contentForSort(b)) * (sort === "alphabetically-ascending" ? 1 : -1));
				return {
					total: base.total + docs.length,
					hits: merged.slice(0, request.size ?? 50),
					buckets: { ...base.buckets, types: mergeBucketCounts([...base.buckets.types ?? [], ...countsByType(docs)]) },
				};
			}

			const body = buildSearchBody(request, sort, process.env.ES_SCHEMA_VERSION ?? SEARCH_SCHEMA_VERSION);
			if (request.scope === "function" && process.env.ES_FUNCTIONS_INDEX) {
				body.index = process.env.ES_FUNCTIONS_INDEX;
			}
			return mapSearchResponse(await esHttpPost(`/${body.index}/_search`, body.body));
		},
	}),

	autocomplete: defineAction({
		input: autocompleteInputSchema,
		handler: async (input) => {
			const request = {
				...input,
				channel: input.channel ?? DEFAULT_CHANNEL,
				scope: (input.scope ?? "all") as SearchScope,
			};

			if (mockBackend()) {
				const types = scopeTypes(request.scope);
				const esSuggestions = fixtureAutocomplete(request, types);
				const docs = (await documentationEntries()).filter((entry) => matchesQuery(entry.title, request.query.toLowerCase()));
				if ((!types || types.includes("documentation")) && docs.length > 0) {
					esSuggestions.push(
						...docs.slice(0, 5).map((entry): AutocompleteHit => ({
							type: "documentation",
							name: entry.title,
							repo: entry.ref ? filteredInvalid(entry.ref.owner, entry.ref.repo) : undefined,
							description: entry.description,
						})),
					);
				}
				return esSuggestions;
			}

			const body = buildAutocompleteBody(request, process.env.ES_SCHEMA_VERSION ?? SEARCH_SCHEMA_VERSION);
			if (process.env.ES_FUNCTIONS_INDEX && request.scope === "function") body.index = process.env.ES_FUNCTIONS_INDEX;
			const raw = await esHttpPost(`/${body.index}/_search`, body.body);
			return (raw.hits?.hits ?? []).flatMap((hit): AutocompleteHit[] => {
				const source = hit._source ?? {};
				const type = String(source.type ?? "") as SearchTypeValue;
				const resolved = source.flake_resolved as { owner?: string; repo?: string } | undefined;
				const repo = resolved ? filteredInvalid(resolved.owner, resolved.repo) : undefined;
				if (type === "package" || type === "app") {
					if (!source.package_attr_name) return [];
					return [{ type, name: String(source.package_attr_name), repo, description: source.package_description ? String(source.package_description) : null }];
				}
				if (type === "option" || type === "home-manager-option" || type === "darwin-option") {
					if (!source.option_name) return [];
					return [{ type, name: String(source.option_name), repo, description: source.option_description ? String(source.option_description) : null }];
				}
				if (type === "function") {
					if (!source.function_name) return [];
					return [{ type, name: String(source.function_name), repo, description: source.function_description ? String(source.function_description) : null }];
				}
				if (type === "documentation") {
					if (!source.doc_title) return [];
					return [{ type, name: String(source.doc_title), repo, description: source.doc_description ? String(source.doc_description) : null }];
				}
				return [];
			});
		},
	}),

	getItem: defineAction({
		input: itemInputSchema,
		handler: async (input) => {
			const channel = input.channel ?? DEFAULT_CHANNEL;
			if (mockBackend()) return fixtureItem(input.name, input.type);

			const nameField: Record<string, string> = {
				package: "package_attr_name",
				app: "package_attr_name",
				option: "option_name",
				"home-manager-option": "option_name",
				"darwin-option": "option_name",
				function: "function_name",
			};
			const filter: object[] = [{ term: { type: { value: input.type } } }, { term: { [nameField[input.type]]: input.name } }];

			const parsed = input.ref ? parseFlakeRef(input.ref) : undefined;
			const source = parsed?.source;
			if (source && source.owner && source.repo) {
				filter.push({
					nested: {
						path: "flake_resolved",
						query: {
							bool: {
								must: [
									{ term: { "flake_resolved.owner": source.owner } },
									{ term: { "flake_resolved.repo": source.repo } },
								],
							},
						},
					},
				});
			} else if (source?.url) {
				filter.push({ term: { "flake_source.url": source.url } });
			}

			const body = {
				size: 20,
				query: { bool: { filter: filter.filter(Boolean) } },
			};
			const raw = await esHttpPost(`/${channelIndex(channel, process.env.ES_SCHEMA_VERSION ?? SEARCH_SCHEMA_VERSION)}/_search`, body);
			const hits = (raw.hits?.hits ?? []).filter((hit) => hit._source);
			if (hits.length === 0) return null;
			const targets = hits.map((hit) => {
				const source = hit._source!;
				const type = String(source.type ?? "") as SearchTypeValue;
				const mapped: { pkg?: PackageSource; opt?: OptionSource; fn?: FunctionSource } = {};
				if (type === "package" || type === "app") mapped.pkg = source as unknown as PackageSource;
				else if (type === "option" || type === "home-manager-option" || type === "darwin-option" || type === "service") mapped.opt = source as unknown as OptionSource;
				else if (type === "function") mapped.fn = source as unknown as FunctionSource;
				return mapped;
			});
			return { item: targets[0]!, related: targets.slice(1) };
		},
	}),
};

function countsByType(hits: SearchHit[]): Array<{ name: string; docCount: number }> {
	const counts = new Map<string, number>();
	for (const hit of hits) counts.set(hit.type, (counts.get(hit.type) ?? 0) + 1);
	return [...counts.entries()].map(([name, docCount]) => ({ name, docCount }));
}

function mergeBucketCounts(buckets: Array<{ name: string; docCount: number }>): Array<{ name: string; docCount: number }> {
	const counts = new Map<string, number>();
	for (const bucket of buckets) counts.set(bucket.name, (counts.get(bucket.name) ?? 0) + bucket.docCount);
	return [...counts.entries()].map(([name, docCount]) => ({ name, docCount }));
}

function filteredInvalid(owner: string | undefined, repo: string | undefined): string | undefined {
	const joined = [owner, repo].filter((part) => typeof part === "string" && part.length > 0).join("/");
	return joined.length > 0 ? joined : undefined;
}
