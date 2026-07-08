<script lang="ts">
	/**
	 * GitHub-style NixOS search: global input, scope tabs with live counts,
	 * debounced typeahead + suggestions, keyboard navigation (↑/↓/Enter/Esc,
	 * `/` + Ctrl+K focus), URL-synced state, flake-reference chips and
	 * per-result expansion cards. Backend bridged through src/actions/index.ts.
	 */
	import { CHANNELS, DEFAULT_CHANNEL } from "../../search/query";
	import { extractChips, searchLive, suggestionsLive } from "../../search/api";
	import { parseFlakeRef, attrToPackageQuery, attrToOptionsQuery, refToRepoTag, type ParsedFlakeRef } from "../../search/flake-ref";
	import { settings } from "../../settings.svelte";
	import type { AutocompleteHit, SearchHit, SearchScope, SearchResult } from "../../search/types";
	import ResultCard from "./ResultCard.svelte";
	import TypeaheadSuggestions from "./TypeaheadSuggestions.svelte";
	import { onMount } from "svelte";
	import Icon from "./Icon.svelte";

	const PAGE_SIZE = 30;
	const DEBOUNCE_MS = 180;

	type Tab = { id: SearchScope; label: string };

	const TABS: Tab[] = [
		{ id: "all", label: "All" },
		{ id: "package", label: "Packages" },
		{ id: "option", label: "Options" },
		{ id: "function", label: "Functions" },
		{ id: "documentation", label: "Documentation" },
	];

	interface SearchStoreState {
		raw: string;
		scope: SearchScope;
		channel: string;
		repo?: string;
		result?: SearchResult;
		suggestions: AutocompleteHit[];
		flakeRef?: ParsedFlakeRef;
		totalPerType: Record<string, number>;
		loading: boolean;
		error: string | null;
		suggestionsOpen: boolean;
		activeIndex: number;
	}

	const store = $state<SearchStoreState>({
		raw: "",
		scope: "all",
		channel: DEFAULT_CHANNEL,
		repo: undefined,
		result: undefined,
		suggestions: [],
		flakeRef: undefined,
		totalPerType: {},
		loading: false,
		error: null,
		suggestionsOpen: false,
		activeIndex: -1,
	});

	let inputElement: HTMLInputElement | null = $state(null);
	let searchTimer: ReturnType<typeof setTimeout> | undefined;
	let suggestionsTimer: ReturnType<typeof setTimeout> | undefined;

	/** Runs one search round immediately. */
	async function runSearch(fromPage: number): Promise<SearchHit[] | null> {
		const chips = extractChips(store.raw);
		let repo = chips.chips.find((chip) => chip.type === "repo")?.value;
		let searchText = chips.text;
		if (!repo) {
			const ref = parseFlakeRef(store.raw);
			if (ref.kind !== "invalid") {
				const repoTag = refToRepoTag(ref);
				const attrName = attrToPackageQuery(ref) ?? attrToOptionsQuery(ref) ?? ref.attrPath;
				if (repoTag) {
					if (!searchText && attrName) searchText = attrName;
					repo = repoTag;
				}
			}
		}
		if (fromPage > 0) {
			store.loading = true;
		}
		const round = await searchLive({ raw: searchText, scope: store.scope, channel: store.channel, repo, sort: settings.sorting, from: fromPage, size: PAGE_SIZE });
		if (fromPage > 0) {
			store.loading = false;
		}
		if (round.result instanceof Error) {
			if (round.result.message !== "superseded") store.error = round.result.message;
			return null;
		}
		// Only pagination merges into the previous pages; the page-0 path
		// avoids reading store.result so no effect-tracking loop can start.
		const previousHits = fromPage > 0 ? store.result?.hits ?? [] : [];
		store.result = { total: round.result.total, buckets: round.result.buckets ?? {}, hits: [...previousHits, ...round.result.hits] };
		store.totalPerType = Object.fromEntries((round.result.buckets?.["types"] ?? []).map((bucket) => [bucket.name, bucket.docCount]));
		store.error = null;
		return store.result.hits;
	}

	function scheduleRound(delay = DEBOUNCE_MS) {
		clearTimeout(searchTimer);
		searchTimer = setTimeout(() => void runSearch(0), delay);
	}

	function scheduleSuggestions() {
		clearTimeout(suggestionsTimer);
		suggestionsTimer = setTimeout(async () => {
			const trimmed = store.raw.trim();
			if (!trimmed) {
				store.suggestions = [];
				store.flakeRef = undefined;
				store.suggestionsOpen = false;
				return;
			}
			const round = await suggestionsLive(trimmed, store.scope, store.channel, store.repo);
			store.suggestions = round.suggestions;
			store.flakeRef = round.flakeRef;
			store.suggestionsOpen = true;
			store.activeIndex = round.flakeRef ? -1 : (round.suggestions.length > 0 ? 0 : -1);
		}, 120);
	}

	/** URL query param synchronize (Route.elm parity): query/channel/type/repo + tags. */
	function persistUrlParams() {
		const params = new URLSearchParams(window.location.search);
		if (store.raw) params.set("query", store.raw);
		else params.delete("query");
		if (store.channel !== DEFAULT_CHANNEL) params.set("channel", store.channel);
		else params.delete("channel");
		if (store.scope === "all") params.delete("type");
		else params.set("type", store.scope);
		if (store.repo) params.set("repo", store.repo);
		else params.delete("repo");
		const serialized = params.toString();
		history.replaceState(null, "", serialized ? `?${serialized}` : window.location.pathname);
	}

	function commitPendingChips(input: string): string {
		if (!input.endsWith(" ")) return input;
		const { text, chips } = extractChips(input);
		for (const chip of chips) {
			if (chip.type === "repo") store.repo = chip.value;
		}
		return text.trim();
	}

	function onRawInput() {
		store.raw = commitPendingChips(store.raw);
		scheduleSuggestions();
		scheduleRound();
		persistUrlParams();
	}

	/** -1: no active suggestion; else suggestion index (flake-ref chip sits at -1). */
	function openSuggestion(index: number): void {
		const flakeRefSuggestion = store.flakeRef && index === -1;
		if (flakeRefSuggestion && store.flakeRef) {
			applyFlakeRef(store.flakeRef);
			persistUrlParams();
			return;
		}
		const suggestion = store.suggestions[index];
		if (!suggestion) {
			store.suggestionsOpen = false;
			return;
		}
		store.suggestionsOpen = false;
		if (suggestion.type === "package" || suggestion.type === "app") selectScope("package");
		else if (suggestion.type === "option" || suggestion.type === "home-manager-option" || suggestion.type === "darwin-option") selectScope("option");
		else if (suggestion.type === "function") selectScope("function");
		else if (suggestion.type === "documentation") selectScope("documentation");
		store.raw = suggestion.name;
		runSearch(0);
		persistUrlParams();
	}

	function applyFlakeRef(ref: ParsedFlakeRef): void {
		store.repo = refToRepoTag(ref) ?? store.repo;
		store.raw = attrToPackageQuery(ref) ?? attrToOptionsQuery(ref) ?? ref.attrPath ?? ref.whole;
		store.suggestionsOpen = false;
		runSearch(0);
	}

	function onKeydown(event: KeyboardEvent) {
		const interactive = store.suggestionsOpen && (store.suggestions.length > 0 || store.flakeRef !== undefined);
		if (interactive) {
			if (event.key === "ArrowDown") {
				event.preventDefault();
				const max = store.suggestions.length - 1;
				if (max >= 0) store.activeIndex = Math.min(store.activeIndex + 1, max);
				return;
			}
			if (event.key === "ArrowUp") {
				event.preventDefault();
				store.activeIndex = Math.max(store.activeIndex - 1, store.flakeRef ? -1 : 0);
				return;
			}
			if (event.key === "Enter") {
				event.preventDefault();
				openSuggestion(store.activeIndex);
				return;
			}
			if (event.key === "Escape") {
				store.suggestionsOpen = false;
				return;
			}
		}
		if (event.key === "Escape") {
			clearTimeout(searchTimer);
			clearTimeout(suggestionsTimer);
			store.raw = "";
			store.result = undefined;
			store.repo = undefined;
			invalidateRounds();
			persistUrlParams();
		}
	}

	function onDocumentKeydown(event: KeyboardEvent) {
		const target = event.target as HTMLElement | null;
		const typing = target?.tagName === "INPUT" || target?.tagName === "TEXTAREA" || target?.isContentEditable;
		if (event.key === "/" && !typing) {
			event.preventDefault();
			inputElement?.focus();
			inputElement?.select();
		}
		if (event.key === "k" && (event.ctrlKey || event.metaKey)) {
			event.preventDefault();
			inputElement?.focus();
			inputElement?.select();
		}
	}

	function selectScope(scope: SearchScope) {
		store.scope = scope;
		persistUrlParams();
		void runSearch(0);
	}

	// One-time seeding from URL (effect bodies would re-run whenever the
	// search round updates store.result and would loop the search).
	onMount(() => {
		const params = new URLSearchParams(window.location.search);
		const queryParam = params.get("query");
		const channelParam = params.get("channel");
		const scopeParam = params.get("type");
		const repoParam = params.get("repo");
		if (channelParam) store.channel = channelParam;
		if (scopeParam && TABS.some((tab) => tab.id === scopeParam)) store.scope = scopeParam as SearchScope;
		if (repoParam) store.repo = repoParam;
		if (queryParam) {
			store.raw = queryParam;
			void runSearch(0);
		}
	});

	// Re-run the current round when the global sorting preference changes
	// (reads only the sorting field, so no result-store tracking loops).
	$effect(() => {
		const sort = settings.sorting;
		if (store.result && store.raw.trim().length > 0) void runSearch(0);
		return sort;
	});

	/** Scope tabs aggregate the raw ES `type` buckets they cover. */
	const SCOPE_TYPE_KEYS: Record<SearchScope, string[] | null> = {
		all: null,
		package: ["package", "app"],
		option: ["option", "home-manager-option", "darwin-option"],
		function: ["function"],
		documentation: ["documentation"],
	};

	function scopeCount(scope: SearchScope): number | undefined {
		const keys = SCOPE_TYPE_KEYS[scope];
		if (!keys) return undefined;
		return keys.reduce((sum, key) => sum + (store.totalPerType[key] ?? 0), 0);
	}


</script>

<svelte:window onkeydown={onDocumentKeydown} onclick={(event) => {
	if (!event.defaultPrevented) store.suggestionsOpen = false;
}} />

<section class="w-full flex flex-col items-stretch relative" aria-label="NixOS search">
	<form
		class="flex items-stretch rounded-2xl border border-primary-white-25 dark:border-primary-white-15 bg-secondary-afghani-blue-15 dark:bg-secondary-afghani-blue-25 focus-within:border-secondary-afghani-blue-55 transition-colors overflow-hidden"
		role="search"
		onsubmit={(event) => {
			event.preventDefault();
			store.raw = inputElement?.value ?? store.raw;
			void runSearch(0);
		}}
	>
		<div class="relative flex-1 flex items-center">
			<span class="absolute left-3 text-primary-black-45 dark:text-primary-white-55 pointer-events-none"><Icon name="magnify" size="1.2em" /></span>
			<input
				bind:this={inputElement}
				bind:value={store.raw}
				oninput={onRawInput}
				onkeydown={onKeydown}
				type="search"
				name="query"
				autocomplete="off"
				spellcheck="false"
				placeholder="Search packages, options, functions, docs — try nixpkgs#hello"
				aria-label="Search NixOS"
				aria-controls="search-suggestions"
				class="w-full bg-transparent text-primary-black-25 dark:text-primary-white pl-10 pr-10 py-3 min-h-[48px] focus:outline-none text-[15px]"
			/>
		</div>

		<button type="submit" aria-label="Run search" class="px-4 text-primary-black-25 dark:text-primary-white bg-secondary-afghani-blue-35 hover:bg-secondary-afghani-blue-45 dark:bg-secondary-afghani-blue-45 dark:hover:bg-secondary-afghani-blue-55 transition-colors">
			<Icon name="magnify" size="1.25em" />
		</button>
	</form>

	{#if store.repo}
		<div class="mt-2 flex flex-wrap items-center gap-2 text-sm" id="tags-container">
			<span class="flex items-center gap-1 bg-secondary-afghani-blue-55 text-primary-white px-2 py-1 rounded-full text-xs">
				repo:{store.repo}
				<button type="button" class="hover:text-primary-white-85" aria-label="Remove repo filter" onclick={() => { store.repo = undefined; persistUrlParams(); void runSearch(0); }}>
					<Icon name="close" size="0.8em" />
				</button>
			</span>
		</div>
	{/if}

	{#if store.suggestionsOpen && (store.suggestions.length > 0 || store.flakeRef)}
		<ul
			id="search-suggestions"
			role="listbox"
			aria-label="Search suggestions"
			onclick={(event) => {
				const li = (event.target as HTMLElement).closest("li");
				if (!li) return;
				const flakeIndex = li.getAttribute("data-flake-ref-suggestion") !== null;
				const index = flakeIndex ? -1 : [...(document.getElementById("search-suggestions")?.children ?? [])].findIndex((child) => child === li);
				void openSuggestion(index);
			}}
			class="absolute z-40 mt-1 w-full bg-primary-white dark:bg-primary-black-25 rounded-lg shadow-lg border border-primary-white-25 dark:border-primary-white-15 overflow-hidden"
		>
			<TypeaheadSuggestions suggestions={store.suggestions} activeIndex={store.activeIndex} flakeRef={store.flakeRef} />
		</ul>
	{/if}

	<div class="mt-4 flex items-center gap-1" role="tablist" aria-label="Search scope">
		{#each TABS as tab (tab.id)}
			<button
				type="button"
				role="tab"
				aria-selected={store.scope === tab.id}
				class="rounded-lg px-3 py-1.5 text-sm transition-colors {store.scope === tab.id ? 'bg-secondary-afghani-blue-55 text-primary-white' : 'text-primary-black-25 dark:text-primary-white-75 hover:bg-secondary-afghani-blue-15'}"
				onclick={() => selectScope(tab.id)}
			>
				{tab.label}
				{#if scopeCount(tab.id) !== undefined && scopeCount(tab.id)! > 0}
					<span class="ml-1 text-xs opacity-70">{scopeCount(tab.id)}</span>
				{/if}
			</button>
		{/each}

		<select
			bind:value={store.channel}
			aria-label="NixOS channel"
			class="ml-auto text-sm rounded-lg bg-secondary-afghani-blue-15 text-primary-black-25 dark:text-primary-white-75 py-1.5"
			onchange={() => persistUrlParams()}
		>
			{#each CHANNELS as channel (channel)}
				<option value={channel} selected={channel === store.channel} class="text-primary-black-25">channel {channel}</option>
			{/each}
		</select>
	</div>

	<div class="mt-4 space-y-2" aria-busy={store.loading}>
		{#if store.error}
			<div class="rounded-lg border border-accent-norwegian-pink-55 bg-accent-norwegian-pink-15 px-4 py-3 text-sm" role="alert">
				<p class="font-medium">Search failed</p>
				<p class="text-xs mt-1">{store.error}</p>
			</div>
		{:else if store.result && store.result.hits}
			{#if store.result.hits.length > 0}
				<p class="text-xs text-primary-black-45 dark:text-primary-white-45 px-1">
					{store.result.total} result{store.result.total === 1 ? "" : "s"}{store.repo ? ` · repo ${store.repo}` : ""}{store.channel ? ` · channel ${store.channel}` : ""}
				</p>
				<ul class="divide-y divide-primary-white-15 rounded-2xl border border-primary-white-15 overflow-hidden">
					{#each store.result.hits as hit, index (index)}
						<ResultCard {hit} />
					{/each}
				</ul>
				{#if store.result.hits.length < store.result.total}
					<div class="flex justify-center py-3">
						<button
							type="button"
							class="rounded-lg border border-secondary-afghani-blue-55 px-4 py-2 text-sm hover:bg-secondary-afghani-blue-15 transition-colors"
							onclick={() => void runSearch(store.result!.hits.length)}
							disabled={store.loading}
						>
							Show more ({store.result.total - store.result.hits.length} left)
						</button>
					</div>
				{/if}
			{:else}
				<div class="text-center text-primary-black-45 dark:text-primary-white-45 py-12">
					<p class="font-medium text-primary-black-25 dark:text-primary-white-75">We couldn't find any {store.scope === "all" ? "items" : `${store.scope}s`} matching “{store.raw}”</p>
					<p class="mt-1 text-sm">Accidentally clicked? <a class="underline" href="https://nixos.org">Head back to NixOS.org</a></p>
				</div>
			{/if}
		{/if}
	</div>
</section>
