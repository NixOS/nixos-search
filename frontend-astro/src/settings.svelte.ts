export type Appearance = "system" | "dark" | "light";
export type Sorting = "best-match" | "alphabetically-ascending" | "alphabetically-descending";
export type AppIcons = "show" | "hide";

const SETTINGS_KEY = "nixos-search:settings";
/** Pre-multi-setting storage key; migrated into SETTINGS_KEY, never written anymore. */
const LEGACY_APPEARANCE_KEY = "nixos-search:appearance";

function readStored(): Partial<{ appearance: Appearance; sorting: Sorting; appIcons: AppIcons }> {
	if (typeof window === "undefined") return {};
	try {
		const merged = window.localStorage.getItem(SETTINGS_KEY);
		if (merged) return JSON.parse(merged) ?? {};
		const legacy = window.localStorage.getItem(LEGACY_APPEARANCE_KEY);
		if (legacy === "dark" || legacy === "light") return { appearance: legacy };
	} catch {
		// corrupted or unavailable storage: fall through to defaults
	}
	return {};
}

export const settings = $state({
	appearance: (readStored().appearance ?? "system") as Appearance,
	sorting: (readStored().sorting ?? "best-match") as Sorting,
	appIcons: (readStored().appIcons ?? "show") as AppIcons,
});

export function resolveTheme(appearance: Appearance): "dark" | "light" {
	return appearance === "system"
		? window.matchMedia("(prefers-color-scheme: dark)").matches
			? "dark"
			: "light"
		: appearance;
}

/** Applies the resolved theme to <html data-theme> (matches @custom-variant dark in styling.css). */
export function applyTheme() {
	document.documentElement.dataset.theme = resolveTheme(settings.appearance);
}

export function persistSettings() {
	try {
		window.localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
	} catch {
		// ignore persistence failures, settings stay in-memory
	}
}
