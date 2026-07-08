<script lang="ts">
	import { settings } from "../../settings.svelte";
	import type { SearchHit } from "../../search/types";
	import Icon from "./Icon.svelte";

	let { hit }: { hit: SearchHit } = $props();

	let expanded = $state(false);

	const iconFor: Record<SearchHit["type"], string> = {
		package: "package",
		app: "package",
		option: "cog",
		"home-manager-option": "cog",
		"darwin-option": "cog",
		service: "cog",
		function: "lambda",
		documentation: "book",
	};

	const labelFor: Record<SearchHit["type"], string> = {
		package: "package",
		app: "app",
		option: "option",
		"home-manager-option": "home-manager option",
		"darwin-option": "darwin option",
		service: "NixOS service",
		function: "function",
		documentation: "documentation",
	};

	const primaryName = $derived(hit.pkg?.attr_name ?? hit.opt?.option_name ?? hit.fn?.function_name ?? hit.doc?.doc_title ?? "");
	const flakeRef = $derived(hit.pkg?.flake_resolved ?? hit.opt?.flake_resolved ?? hit.doc?.doc_flake_ref ?? null);

	function copyText(text: string) {
		void navigator.clipboard?.writeText(text);
	}
</script>

<li aria-expanded={expanded} data-attr-name={primaryName}>
	<button type="button" class="block w-full text-left" onclick={() => (expanded = !expanded)}>
		<div class="flex items-center gap-3 px-4 py-3">
			{#if settings.appIcons === "show"}
				<span class="text-secondary-afghani-blue-55 shrink-0"><Icon name={iconFor[hit.type]} size="1.25em" /></span>
			{/if}
			<span class="font-semibold text-primary-black-25 dark:text-primary-white-95 truncate">{primaryName}</span>
			{#if settings.appIcons === "show" && hit.pkg?.pversion}
				<span class="text-xs text-primary-black-45 dark:text-primary-white-35">v{hit.pkg.pversion}</span>
			{/if}
			{#if flakeRef && settings.appIcons === "show"}
				<span class="text-xs text-primary-black-45 dark:text-primary-white-35 truncate">{flakeRef.owner ?? ""}{flakeRef.owner && flakeRef.repo ? "/" : ""}{flakeRef.repo ?? flakeRef.url ?? ""}</span>
			{/if}
			<span class="ml-auto text-xs text-primary-black-55 dark:text-primary-white-45 whitespace-nowrap">{labelFor[hit.type]}</span>
		</div>
		{#if hit.pkg?.description ?? hit.opt?.option_description ?? hit.fn?.function_description ?? hit.doc?.doc_description}
			<div class="px-4 pb-2 -mt-1 text-sm text-primary-black-45 dark:text-primary-white-55 line-clamp-2">
				{hit.pkg?.description ?? hit.opt?.option_description ?? hit.fn?.function_description ?? hit.doc?.doc_description}
			</div>
		{/if}
	</button>

	{#if expanded}
		<div class="border-t border-primary-white-75 dark:border-primary-white-15 bg-primary-white-85 dark:bg-primary-black-45 px-4 py-3 text-sm text-primary-black-25 dark:text-primary-white-75 space-y-3">
			{#if hit.pkg}
				<dl class="grid grid-cols-[max-content_1fr] gap-x-4 gap-y-1">
					<dt class="text-primary-black-45 dark:text-primary-white-45">Pname</dt><dd>{hit.pkg.pname}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Version</dt><dd>{hit.pkg.pversion}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Programs</dt>
					<dd class="truncate">{hit.pkg.programs.join(", ")}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Outputs</dt><dd>{hit.pkg.outputs.join(" ")}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">License</dt>
					<dd>{hit.pkg.licenses.map((license) => license.shortName ?? license.fullName).filter(Boolean).join(", ")}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Maintainers</dt>
					<dd>{hit.pkg.maintainers.map((maintainer) => maintainer.name ?? maintainer.github ?? "unknown").join(", ")}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Platforms</dt>
					<dd>{hit.pkg.platforms.join(", ")}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Homepage</dt>
					<dd class="min-w-0 truncate"><a class="text-secondary-afghani-blue-65 underline decoration-dotted" href={hit.pkg.homepage[0]} target="_blank" rel="noreferrer">{hit.pkg.homepage[0]}</a></dd>
					{#if hit.pkg.position}
						<dt class="text-primary-black-45 dark:text-primary-white-45">Position</dt>
						<dd class="truncate"><code class="text-xs">{hit.pkg.position}</code></dd>
					{/if}
				</dl>

				{#if hit.pkg.description && hit.pkg.longDescription}
					<p class="leading-relaxed text-primary-black-25 dark:text-primary-white-75">{hit.pkg.longDescription}</p>
				{/if}

				<div class="flex flex-wrap gap-2">
					{#each [["nix-shell", `nix-shell -p ${hit.pkg.pname}`], ["nix run", `nix run nixpkgs#${hit.pkg.attr_name}`]] as [label, snippet] (label)}
						<code class="flex items-center gap-2 bg-primary-white-95 dark:bg-primary-black-25 rounded-md px-2 py-1 text-xs" title={`Install command: ${snippet}`}>
							<span>{snippet}</span>
							<button type="button" class="text-primary-black-45 hover:text-primary-black-25 dark:text-primary-white-45" onclick={() => copyText(snippet)} aria-label={`Copy ${label} command`}>
								<Icon name="copy" size="0.9em" />
							</button>
						</code>
					{/each}
				</div>
			{:else if hit.opt}
				<dl class="grid grid-cols-[max-content_1fr] gap-x-4 gap-y-1">
					<dt class="text-primary-black-45 dark:text-primary-white-45">Type</dt><dd>{hit.opt.option_type ?? "—"}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Default</dt>
					<dd><code class="break-all">{hit.opt.option_default ?? "—"}</code></dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Example</dt>
					<dd><code class="break-all">{hit.opt.option_example ?? "—"}</code></dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Declared in</dt>
					<dd class="truncate">{hit.opt.option_source ?? "—"}</dd>
				</dl>
			{:else if hit.fn}
				<dl class="grid grid-cols-[max-content_1fr] gap-x-4 gap-y-1">
					<dt class="text-primary-black-45 dark:text-primary-white-45">Scope</dt><dd>{hit.fn.function_scope}</dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Signature</dt><dd><code class="text-xs">{hit.fn.function_signature ?? "—"}</code></dd>
					<dt class="text-primary-black-45 dark:text-primary-white-45">Source</dt><dd><code class="text-xs">{hit.fn.function_lib_source ?? "—"}</code></dd>
				</dl>
				{#if hit.fn.function_description}
					<p>{hit.fn.function_description}</p>
				{/if}
			{:else if hit.doc}
				<a class="text-secondary-afghani-blue-65 underline decoration-dotted break-all" href={hit.doc.doc_link} target="_blank" rel="noreferrer">
					<Icon name="link" size="0.9em" /> {hit.doc.doc_link}
				</a>
			{/if}
		</div>
	{/if}
</li>
