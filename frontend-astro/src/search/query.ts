/**
 * Elasticsearch query construction for the merged per-channel index
 * (schema 48, see flake-info/src/elastic.rs). Transcribed from the legacy
 * frontend/src/Search.elm so relevance behaves like search.nixos.org:
 *
 * - negative `-word` terms become `must_not` wildcard clauses;
 * - positive words must ALL match (cross_fields multi_match, `and`) over
 *   boosted fields, plus `field.*` sub-fields (edge/attr_path) counted at 60%;
 * - each word also gets case-insensitive wildcard clauses over main fields;
 * - dash/underscore variants are queried simultaneously.
 */
import type { SearchHit, SearchRequest, SearchScope, SearchSort, SearchTypeValue, SearchResult, Bucket } from "./types";

export const SEARCH_SCHEMA_VERSION = "48";

declare const __NIXOS_CHANNELS__: string[] | undefined;

/**
 * CI imports every supported channel under `latest-<v>-nixos-<channel>`
 * (.github/workflows/import-to-elasticsearch.yml); the channel list lives in
 * flake.nix#nixosChannels and is injected at build via NIXOS_CHANNELS.
 */
const DEFAULT_CHANNELS: string[] = typeof __NIXOS_CHANNELS__ === "undefined" ? ["26.05", "unstable"] : __NIXOS_CHANNELS__;

export const CHANNELS: string[] = DEFAULT_CHANNELS;

export const DEFAULT_CHANNEL = "unstable";

export function channelIndex(channel: string, schemaVersion: string = SEARCH_SCHEMA_VERSION): string {
	return `latest-${schemaVersion}-nixos-${channel}`;
}

const ALL_SCOPED_TYPES: SearchTypeValue[] = ["package", "app", "option", "home-manager-option", "darwin-option", "service", "function"];

export function scopeTypes(scope: SearchScope): SearchTypeValue[] | null {
	if (scope === "package") return ["package", "app"];
	if (scope === "option") return ["option", "home-manager-option", "darwin-option"];
	if (scope === "function") return ["function"];
	if (scope === "documentation") return ["documentation"];
	return null;
}

interface FieldBoost {
	field: string;
	score: number;
}

/** Exact legacy boosts from frontend/src/Page/Packages.elm. */
const PACKAGE_FIELDS: FieldBoost[] = [
	{ field: "package_attr_name", score: 9.0 },
	{ field: "package_programs", score: 9.0 },
	{ field: "package_pname", score: 6.0 },
	{ field: "package_description", score: 1.3 },
	{ field: "package_longDescription", score: 1.0 },
	{ field: "flake_name", score: 0.5 },
];

const PACKAGE_MAIN_FIELDS = ["package_attr_name"];

/** Exact legacy boosts from frontend/src/Page/Options.elm. */
const OPTION_FIELDS: FieldBoost[] = [
	{ field: "option_name", score: 6.0 },
	{ field: "option_name_query", score: 6.0 },
	{ field: "option_description", score: 1.0 },
	{ field: "flake_name", score: 0.5 },
	{ field: "service_package", score: 3.0 },
	{ field: "service_packages", score: 3.0 },
];

const OPTION_MAIN_FIELDS = ["option_name", "option_name_query"];

/** Functions have no upstream mapping yet; queried behind ES_FUNCTIONS_INDEX. */
const FUNCTION_FIELDS: FieldBoost[] = [
	{ field: "function_name", score: 9.0 },
	{ field: "function_alias_names", score: 6.0 },
	{ field: "function_scope", score: 4.0 },
	{ field: "function_signature", score: 1.5 },
	{ field: "function_description", score: 1.0 },
	{ field: "flake_name", score: 0.5 },
];

const FUNCTION_MAIN_FIELDS = ["function_name"];

/** doc_* fields ride inside the ES `documentation` type when a backend index carries them. */
const DOCUMENTATION_FIELDS: FieldBoost[] = [
	{ field: "doc_title", score: 6.0 },
	{ field: "doc_description", score: 1.0 },
	{ field: "flake_name", score: 0.5 },
];

const DOCUMENTATION_MAIN_FIELDS = ["doc_title"];

/** The grouped "all" scope queries every type with one combined field set. */
const CROSSTYPE_FIELDS: FieldBoost[] = [...PACKAGE_FIELDS, ...OPTION_FIELDS, ...FUNCTION_FIELDS, ...DOCUMENTATION_FIELDS];
const CROSSTYPE_MAIN_FIELDS = [...PACKAGE_MAIN_FIELDS, ...OPTION_MAIN_FIELDS, ...FUNCTION_MAIN_FIELDS, ...DOCUMENTATION_MAIN_FIELDS];

function scopedFields(types: SearchTypeValue[] | null): { fields: FieldBoost[]; mainFields: string[] } {
	if (!types) return { fields: CROSSTYPE_FIELDS, mainFields: CROSSTYPE_MAIN_FIELDS };
	const isPackageOnly = types.every((type) => type === "package" || type === "app");
	const isOptionOnly = types.every((type) => type === "option" || type === "home-manager-option" || type === "darwin-option");
	if (isPackageOnly) return { fields: PACKAGE_FIELDS, mainFields: PACKAGE_MAIN_FIELDS };
	if (isOptionOnly) return { fields: OPTION_FIELDS, mainFields: OPTION_MAIN_FIELDS };
	if (types.length === 1 && types[0] === "function") return { fields: FUNCTION_FIELDS, mainFields: FUNCTION_MAIN_FIELDS };
	if (types.length === 1 && types[0] === "documentation") return { fields: DOCUMENTATION_FIELDS, mainFields: DOCUMENTATION_MAIN_FIELDS };
	return { fields: CROSSTYPE_FIELDS, mainFields: CROSSTYPE_MAIN_FIELDS };
}

/** "programs.discord.enable" ↔ "programs-discord-enable" ↔ "programs_discord_enable". */
function dashUnderscoreVariants(word: string): string[] {
	return [word.replace(/_/g, "-"), word.replace(/-/g, "_"), word];
}

function boostedFields(fields: FieldBoost[]): string[] {
	return fields.flatMap((f) => [`${f.field}^${f.score}`, `${f.field}.*^${f.score * 0.6}`]);
}

function toWildcardClauses(mainFields: string[], words: string[]): object[] {
	const words_unique = [...new Set(words.flatMap(dashUnderscoreVariants))];
	return words_unique.flatMap((word) => mainFields.map((field) => wildcardQuery(field, word)));
}

function wildcardQuery(field: string, word: string) {
	return { wildcard: { [field]: { value: `*${word}*`, case_insensitive: true } } };
}

export function splitPositiveNegative(rawQuery: string): { positive: string[]; negative: string[] } {
	const words = rawQuery.toLowerCase().split(/\s+/).filter((word) => word.length > 0);
	const negative = words.filter((word) => word.startsWith("-") && word.length > 1).map((word) => word.slice(1));
	const positive = words.filter((word) => !word.startsWith("-"));
	return { positive, negative };
}

export function sortExpressions(scope: SearchScope, sort: SearchSort): (Record<string, { order: "asc" | "desc" }> | "_score")[] {
	if (sort === "best-match") return ["_score"];
	const dir = sort === "alphabetically-ascending" ? "asc" : "desc";
	const sortFieldByScope: Record<SearchScope, string | null> = {
		all: null,
		package: "package_attr_name",
		option: "option_name",
		function: "function_name",
		documentation: "doc_title",
	};
	const field = sortFieldByScope[scope];
	if (!field) return ["_score"];
	return [{ [field]: { order: dir } }, "_score"];
}

function typeFilter(types: SearchTypeValue[] | null): object {
	if (!types) return { match_all: {} };
	if (types.length === 1) return { term: { type: { value: types[0], _name: `filter_${types[0]}s` } } };
	return { terms: { type: types, _name: `filter_${types.join("_")}` } };
}

function repoFilters(repo: string | undefined): object[] {
	if (!repo) return [];
	// flake_resolved is nested; owner/repo chips resolve against it.
	const [owner, repoName] = repo.split("/");
	if (repoName) {
		return [
			{
				nested: {
					path: "flake_resolved",
					query: {
						bool: {
							must: [{ term: { "flake_resolved.owner": owner } }, { term: { "flake_resolved.repo": repoName } }],
						},
					},
				},
			},
		];
	}
	return [{ terms: { "flake_resolved.owner": [owner, repo] } }];
}

/** ES raises window errors beyond 10_000 rows; legacy cap mirrors that. */
const MAX_WINDOW = 10000;

export function buildSearchBody(request: SearchRequest, sort: SearchSort, schemaVersion: string = SEARCH_SCHEMA_VERSION): { index: string; body: Record<string, unknown> } {
	const from = request.from ?? 0;
	const size = Math.min(request.size ?? 50, Math.max(0, MAX_WINDOW - from));
	const types = scopeTypes(request.scope);
	const { fields, mainFields } = scopedFields(types);
	const { positive, negative } = splitPositiveNegative(request.query);

	const multiMatch = {
		multi_match: {
			type: "cross_fields",
			query: positive.join(" "),
			analyzer: "whitespace",
			auto_generate_synonyms_phrase_query: false,
			operator: "and",
			_name: `multi_match_${positive.join("_")}`,
			fields: boostedFields(fields),
		},
	};

	const wantsPackageAggs = !types || types.some((type) => type === "package" || type === "app");

	return {
		index: channelIndex(request.channel, schemaVersion),
		body: {
			from,
			size,
			sort: sortExpressions(request.scope, sort),
			track_total_hits: true,
			aggregations: {
				types: { terms: { field: "type", size: 20 } },
				...(wantsPackageAggs
					? {
							package_attr_set: { terms: { field: "package_attr_set", size: 20 } },
							package_license_set: { terms: { field: "package_license_set", size: 20 } },
							package_maintainers_set: { terms: { field: "package_maintainers_set", size: 20 } },
							package_teams_set: { terms: { field: "package_teams_set", size: 20 } },
							package_platforms: { terms: { field: "package_platforms", size: 20 } },
						}
					: {}),
			},
			query: {
				bool: {
					filter: [typeFilter(types), ...repoFilters(request.repo)],
					must_not: toWildcardClauses(mainFields, negative),
					must: [
						{
							dis_max: {
								tie_breaker: 0.7,
								queries: [multiMatch, ...toWildcardClauses(mainFields, positive)],
							},
						},
					],
				},
			},
		},
	};
}

const AUTOCOMPLETE_SOURCE_FIELDS = [
	"type",
	"package_attr_name",
	"package_pname",
	"package_pversion",
	"package_description",
	"package_programs",
	"option_name",
	"option_description",
	"function_name",
	"function_signature",
	"doc_title",
	"flake_name",
];

export function buildAutocompleteBody(request: SearchRequest, schemaVersion: string = SEARCH_SCHEMA_VERSION): { index: string; body: Record<string, unknown> } {
	const types = scopeTypes(request.scope);
	return {
		index: channelIndex(request.channel, schemaVersion),
		body: {
			size: 20,
			_source: AUTOCOMPLETE_SOURCE_FIELDS,
			query: {
				bool: {
					filter: [typeFilter(types), ...repoFilters(request.repo)],
					must: [
						{
							multi_match: {
								type: "bool_prefix",
								query: request.query,
								fuzziness: "AUTO:4,7",
								fields: ["package_attr_name^2", "package_pname", "package_programs", "option_name^2", "function_name^2", "doc_title", "flake_name"],
							},
						},
					],
				},
			},
		},
	};
}

interface ESHit {
	_score?: number;
	_source?: Record<string, unknown>;
}

interface ESAggregationBucket {
	key: string | number;
	doc_count: number;
}

export interface ESResponse {
	hits?: {
		hits?: ESHit[];
		total?: { value: number } | number;
	};
	aggregations?: Record<string, { buckets?: ESAggregationBucket[] }>;
}

export function scopeForTypes(types: SearchTypeValue[]): SearchScope {
	if (ALL_SCOPED_TYPES.every((t) => types.includes(t))) return "all";
	if (types.every((t) => t === "package" || t === "app")) return "package";
	if (types.every((t) => t === "option" || t === "home-manager-option" || t === "darwin-option")) return "option";
	if (types.every((t) => t === "function")) return "function";
	if (types.every((t) => t === "documentation")) return "documentation";
	return "all";
}

export function mapSearchResponse(raw: ESResponse): SearchResult {
	const hits = (raw.hits?.hits ?? []).map((hit): SearchHit => {
		const source = hit._source ?? {};
		const type = String(source.type ?? "") as SearchTypeValue;
		const mapped: SearchHit = { type, score: hit._score ?? 0 };
		if (type === "package" || type === "app") mapped.pkg = source as unknown as NonNullable<SearchHit["pkg"]>;
		else if (type === "option" || type === "home-manager-option" || type === "darwin-option" || type === "service") mapped.opt = source as unknown as NonNullable<SearchHit["opt"]>;
		else if (type === "function") mapped.fn = source as unknown as NonNullable<SearchHit["fn"]>;
		else if (type === "documentation") mapped.doc = source as unknown as NonNullable<SearchHit["doc"]>;
		return mapped;
	});

	const buckets: Record<string, Bucket[]> = {};
	for (const [name, agg] of Object.entries(raw.aggregations ?? {})) {
		if (agg?.buckets) buckets[name] = agg.buckets.map((bucket) => ({ name: String(bucket.key), docCount: bucket.doc_count }));
	}

	const totalRaw = raw.hits?.total;
	return { total: typeof totalRaw === "number" ? totalRaw : totalRaw?.value ?? 0, hits, buckets };
}
