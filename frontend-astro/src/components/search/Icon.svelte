<script lang="ts">
	import { ICONS } from "../../search/icons";

	let { name, size = "1em" }: { name: string; size?: string } = $props();

	const spec = $derived(ICONS[name] ?? ICONS.package);
</script>

<svg viewBox={spec.viewBox} width={size} height={size} fill="currentColor" aria-hidden="true">
	<path d={spec.body} />
</svg>
