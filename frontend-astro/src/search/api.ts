/**
 * Browser-side API for the Astro server actions (src/actions/index.ts).
 * `astro:actions` has no AbortSignal, so in-flight rounds get superseded by a
 * generation token: results from a stale generation are dropped.
 */
import { actions } from "astro:actions";
import type { AutocompleteHit, SearchScope, SearchSort, SearchResult } from "./types";
import { parseFlakeRef, type ParsedFlakeRef } from "./flake-ref";

export interface SearchQuery {
	raw: string;
	scope: SearchScope;
	channel: string;
	repo?: string;
	sort: SearchSort;
	from: number;
	size: number;
}

let searchGeneration = 0;
let autocompleteGeneration = 0;

export function invalidateRounds() {
	searchGeneration += 1;
	autocompleteGeneration += 1;
}

/** Chips typed inline (`repo:owner/repo`, `channel:unstable`, `type:package`). */
export function extractChips(raw: string): { text: string; chips: { type: string; value: string }[] } {
	const chips: { type: string; value: string }[] = [];
	let pending = "";
	for (const token of raw.split(/\s+/)) {
		const match = token.match(/^(repo|channel|type):(.+)$/);
		if (match && match[2]) {
			chips.push({ type: match[1], value: match[2] });
		} else {
			pending = `${pending} ${token}`.trim();
		}
	}
	return { text: pending, chips };
}

/** Runs the search action; drops results if a newer round started meanwhile.
 * `astro:actions` returns `{ data, error }` (client handleAction unwraps only
 * in `orThrow`), so both envelopes are handled here. */
interface ActionEnvelope<T> { data?: T; error?: { message?: string } }

export async function searchLive(query: SearchQuery): Promise<{ round: number; result: SearchResult | Error }> {
	const round = ++searchGeneration;
	const empty: SearchResult = { total: 0, hits: [], buckets: {} };
	try {
		const envelope = (await actions.search({ query: query.raw, scope: query.scope, channel: query.channel, repo: query.repo, sort: query.sort, from: query.from, size: query.size })) as ActionEnvelope<SearchResult>;
		if (round !== searchGeneration) return { round, result: new Error("superseded") };
		if (envelope.error) return { round, result: new Error(envelope.error.message ?? "search failed") };
		return { round, result: envelope.data ?? empty };
	} catch (error) {
		if (round !== searchGeneration) return { round, result: new Error("superseded") };
		return { round, result: error instanceof Error ? error : new Error(String(error)) };
	}
}

export interface AutocompleteRound {
	round: number;
	suggestions: AutocompleteHit[];
	/** When the typed text reads like a flake ref, the parsed reference. */
	flakeRef?: ParsedFlakeRef;
}

export async function suggestionsLive(rawInput: string, scope: SearchScope, channel: string, repo?: string): Promise<AutocompleteRound> {
	const round = ++autocompleteGeneration;
	const flakeRef = rawInput.trim().length >= 3 ? parseFlakeRef(rawInput) : undefined;
	try {
		const envelope = (await actions.autocomplete({ query: rawInput, scope, channel, repo })) as ActionEnvelope<AutocompleteHit[]>;
		if (round !== autocompleteGeneration) return { round, suggestions: [] };
		if (envelope.error) return { round, suggestions: [] };
		return { round, suggestions: envelope.data ?? [], flakeRef: flakeRef?.kind === "invalid" ? undefined : flakeRef };
	} catch {
		if (round === autocompleteGeneration) return { round, suggestions: [] };
		return { round, suggestions: [] };
	}
}
