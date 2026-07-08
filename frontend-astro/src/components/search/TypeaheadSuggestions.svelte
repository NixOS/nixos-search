<script lang="ts">
	import type { AutocompleteHit } from "../../search/types";
	import type { ParsedFlakeRef } from "../../search/flake-ref";
	import Icon from "./Icon.svelte";

	let {
		suggestions = [],
		activeIndex = -1,
		flakeRef,
	}: { suggestions?: AutocompleteHit[]; activeIndex?: number; flakeRef?: ParsedFlakeRef } = $props();

	const typeLabel: Record<string, string> = {
		package: "package",
		app: "app",
		option: "option",
		"home-manager-option": "home-manager option",
		"darwin-option": "darwin option",
		function: "function",
		documentation: "documentation",
	};

	const ICON_FOR_TYPE: Record<string, string> = {
		package: "package",
		app: "package",
		option: "cog",
		"home-manager-option": "cog",
		"darwin-option": "cog",
		function: "lambda",
		documentation: "book",
	};
</script>

{#if flakeRef}
	<li class="px-3 pt-2 pb-1 text-xs font-medium text-primary-black-45 dark:text-primary-white-45 uppercase tracking-wide">
		Flake reference
	</li>
	<li
		role="option"
		aria-selected={activeIndex === -1}
		class="px-3 py-2 cursor-pointer aria-selected:bg-primary-white-75 dark:aria-selected:bg-primary-black-55"
		data-flake-ref-suggestion={flakeRef.whole}
	>
		<span class="flex items-center gap-2 text-sm">
			<Icon name="home" size="0.95em" />
			<code class="font-medium break-all">{flakeRef.whole}</code>
		</span>
		{#if flakeRef.source?.owner}
			<span class="mt-0.5 block pl-6 text-xs text-primary-black-45 dark:text-primary-white-45">{flakeRef.source.owner}{flakeRef.source.repo ? `/${flakeRef.source.repo}` : ""}</span>
		{/if}
	</li>
{/if}

{#each suggestions as suggestion, index (suggestion.type + suggestion.name)}
	<li
		role="option"
		aria-selected={index === activeIndex}
		class="px-3 py-2 cursor-pointer aria-selected:bg-primary-white-75 dark:aria-selected:bg-primary-black-55 flex items-start gap-2"
		data-suggestion-type={suggestion.type}
		data-suggestion-name={suggestion.name}
	>
		<span class="mt-0.5 text-secondary-afghani-blue-55"><Icon name={ICON_FOR_TYPE[suggestion.type] ?? "package"} size="0.95em" /></span>
		<span class="min-w-0">
			<span class="block text-sm font-medium truncate">{suggestion.name}</span>
			{#if suggestion.repo}
				<span class="block text-xs text-primary-black-45 dark:text-primary-white-45 truncate">{suggestion.repo} · {typeLabel[suggestion.type] ?? suggestion.type}</span>
			{/if}
		</span>
	</li>
{/each}

{#if suggestions.length === 0 && !flakeRef}
	<li class="px-3 py-2 text-sm text-primary-black-45 dark:text-primary-white-45">No suggestions</li>
{/if}
