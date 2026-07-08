<script lang="ts">
	import type { Snippet } from "svelte";
	import { applyTheme, persistSettings, settings } from "../settings.svelte.ts";

	let { children } = $props() satisfies { children?: Snippet };

	// Panel visibility: closed until the gear button is clicked.
	let open = $state(false);
	let root = $state<HTMLElement>();

	// Reacts to appearance changes and the OS color-scheme while on "system",
	// and persists every setting change as it happens.
	$effect(() => {
		applyTheme();
		persistSettings();

		const prefersDark = window.matchMedia("(prefers-color-scheme: dark)");
		function onSchemeChange() {
			if (settings.appearance === "system") applyTheme();
		}

		prefersDark.addEventListener("change", onSchemeChange);
		return () => prefersDark.removeEventListener("change", onSchemeChange);
	});

	function toggle() {
		open = !open;
	}

	function close() {
		open = false;
	}

	function onClickOutside(event: MouseEvent) {
		if (open && root && !root.contains(event.target as Node)) close();
	}

	function onKeyDown(event: KeyboardEvent) {
		if (open && event.key === "Escape") close();
	}
</script>

<svelte:window onclick={onClickOutside} onkeydown={onKeyDown} />

<li bind:this={root} class="relative">
	<button
		type="button"
		onclick={toggle}
		aria-expanded={open}
		aria-haspopup="true"
		aria-label="Open settings"
		class="flex bg-secondary-afghani-blue-55 hover:bg-secondary-afghani-blue-45 p-1 rounded-xl h-8 w-8 transition-colors items-center justify-center cursor-pointer"
	>
		{@render children?.()}
	</button>

	{#if open}
		<div class="absolute right-0 top-full z-50 mt-2 flex w-64 flex-col gap-2 rounded-xl bg-primary-white-95 p-3 text-primary-black-25 shadow-lg">
			<label class="flex flex-col gap-0.5 text-sm font-medium" for="appearance">
				Appearance
				<select id="appearance" name="Appearance" bind:value={settings.appearance}>
					<option value="system">System</option>
					<option value="dark">Dark</option>
					<option value="light">Light</option>
				</select>
			</label>

			<label class="flex flex-col gap-0.5 text-sm font-medium" for="sorting">
				Sorting
				<select id="sorting" name="Sorting" bind:value={settings.sorting}>
					<option value="best-match">Best Match</option>
					<option value="alphabetically-ascending">Alphabetically Ascending</option>
					<option value="alphabetically-descending">Alphabetically Descending</option>
				</select>
			</label>

			<label class="flex flex-col gap-0.5 text-sm font-medium" for="app-icons">
				App Icons
				<select id="app-icons" name="App Icons" bind:value={settings.appIcons}>
					<option value="show">Show</option>
					<option value="hide">Hide</option>
				</select>
			</label>
		</div>
	{/if}
</li>
