/**
 * Minimal Nix flake-reference parser (supports `github:owner/repo[#attr-path]`, `gitlab:…`, `sourcehut:~owner/repo`,
 * plain URLs, `/nix/store` paths, attr-path-only `#foo`, and registry ids like `nixpkgs#hello`).
 * `flake-info/src/data.rs` writes flake_resolved/source with these source kinds.
 */
import type { FlakeRefFragment } from "./types";

export interface ParsedFlakeRef {
	/** everything after `#`, e.g. "packages.x86_64-linux.hello" */
	attrPath?: string;
	/** flake identifier when no explicit scheme (nixpkgs, home-manager, …) */
	id?: string;
	/** resolved source fragment; registry ids resovle through REGISTRY */
	source?: FlakeRefFragment;
	whole: string;
	kind: "flake-ref" | "attr-path-only" | "store-path" | "invalid";
}

/** Registry ids used in Nix search flows → concrete VCS sources. */
export const REGISTRY: Record<string, FlakeRefFragment> = {
	nixpkgs: { type: "github", owner: "NixOS", repo: "nixpkgs" },
	"home-manager": { type: "github", owner: "nix-community", repo: "home-manager" },
	"nix-darwin": { type: "github", owner: "nix-darwin", repo: "nix-darwin" },
};

/** Shorthand forms accepted in queries, mapped to registry ids. */
const ID_ALIASES: Record<string, string> = {
	nixpkgs: "nixpkgs",
	hm: "home-manager",
	"home-manager": "home-manager",
	darwin: "nix-darwin",
	"nix-darwin": "nix-darwin",
};

const SOURCE_RE = /^(github|gitlab|sourcehut|git|path|tarball|dir|file):(.+)$/i;
const URL_RE = /^(https?|git\+https?):\/\/\S+$/i;
const STORE_PATH_RE = /\/nix\/store\/[a-z0-9]+-[^\/]+/i;

function splitAttr(raw: string): { idOrRef: string; attrPath?: string } {
	const hashIndex = raw.indexOf("#");
	if (hashIndex === -1) return { idOrRef: raw };
	return { idOrRef: raw.slice(0, hashIndex), attrPath: raw.slice(hashIndex + 1) || undefined };
}

/** Extracts owner/repo from scheme refs like github:O/R, gitlab:O/R, sourcehut:~O/R. */
function schemeSource(kind: string, rest: string): FlakeRefFragment | undefined {
	const cleaned = rest.split("?")[0];
	if (kind === "sourcehut" && cleaned.startsWith("~")) {
		const [owner, ...repoParts] = cleaned.slice(1).split("/");
		if (!owner || repoParts.length === 0) return undefined;
		return { type: "sourcehut", owner, repo: repoParts.join("/") };
	}
	const firstSlash = cleaned.indexOf("/");
	if (firstSlash < 1) return undefined;
	return { type: kind, owner: cleaned.slice(0, firstSlash), repo: cleaned.slice(firstSlash + 1) };
}

function parseExplicitSource(idOrRef: string): FlakeRefFragment | undefined {
	const scheme = idOrRef.match(SOURCE_RE);
	if (scheme) {
		const kind = scheme[1].toLowerCase();
		if (kind === "github" || kind === "gitlab") return schemeSource(kind, scheme[2]) ?? { type: kind, url: idOrRef };
		if (kind === "sourcehut") return schemeSource("sourcehut", scheme[2]) ?? { type: kind, url: idOrRef };
		return { type: kind, url: idOrRef };
	}

	if (URL_RE.test(idOrRef)) {
		const url = new URL(idOrRef);
		const parts = url.pathname.split("/").filter(Boolean);
		if (/github\.com$/.test(url.hostname) && parts.length >= 2) return { type: "github", owner: parts[0], repo: parts[1], url: idOrRef };
		if (/gitlab/.test(url.hostname) && parts.length >= 2) return { type: "gitlab", owner: parts[0], repo: parts[1], url: idOrRef };
		if (/git\.sr\.ht$/.test(url.hostname) && parts.length >= 2) return { type: "sourcehut", owner: parts[0].replace(/^~/, ""), repo: parts[1], url: idOrRef };
		return { type: "git", url: idOrRef };
	}
	return undefined;
}

/**
 * Parses user-typed search text into a structured flake-reference description.
 * Anything that does not flake-ref-like → kind "invalid" (the UI treats it as a plain query).
 */
export function parseFlakeRef(input: string): ParsedFlakeRef {
	const trimmed = input.trim();
	if (!trimmed) return { whole: "", kind: "invalid" };

	if (STORE_PATH_RE.test(trimmed)) {
		return { whole: trimmed, kind: "store-path" };
	}

	const { idOrRef, attrPath } = splitAttr(trimmed);

	if (!idOrRef && attrPath) {
		return { whole: trimmed, attrPath, kind: "attr-path-only" };
	}

	const registryId = idOrRef ? ID_ALIASES[idOrRef.toLowerCase()] : undefined;
	if (registryId) {
		return { whole: trimmed, attrPath, id: idOrRef, source: REGISTRY[registryId], kind: "flake-ref" };
	}

	if (!idOrRef) return { whole: trimmed, kind: "invalid" };
	if (SOURCE_RE.test(idOrRef) || URL_RE.test(idOrRef)) {
		const source = parseExplicitSource(idOrRef);
		if (!source) return { whole: trimmed, attrPath, kind: "invalid" };
		return { whole: trimmed, attrPath, source, kind: "flake-ref" };
	}

	return { whole: trimmed, kind: "invalid" };
}

/** Whether the raw input reads like a flake ref (used to switch the UI into ref mode). */
export function looksLikeFlakeRef(input: string): boolean {
	return parseFlakeRef(input).kind !== "invalid";
}

/** `owner/repo` chip value usable as the `repo:` search filter. */
export function refToRepoTag(ref: ParsedFlakeRef): string | undefined {
	const s = ref.source;
	if (!s) return undefined;
	if (s.owner && s.repo) return `${s.owner}/${s.repo}`;
	if (s.url) return s.url;
	return s.type ? `${s.type}` : undefined;
}

export function refToFlakeUrl(ref: ParsedFlakeRef): string | undefined {
	const s = ref.source;
	if (s?.url) return s.url;
	if (s?.owner && s.repo) {
		if (s.type === "github") return `https://github.com/${s.owner}/${s.repo}`;
		if (s.type === "gitlab") return `https://gitlab.com/${s.owner}/${s.repo}`;
		if (s.type === "sourcehut") return `https://git.sr.ht/~${s.owner}/${s.repo}`;
	}
	return undefined;
}

/** Package attr paths look like `packages.[legacyPackages].<system>.<pname>` (flake output conventions). */
export function attrToPackageQuery(ref: ParsedFlakeRef): string | undefined {
	if (!ref.attrPath) return undefined;
	const parts = ref.attrPath.split(".");
	if (parts.length === 3 && (parts[0] === "packages" || parts[0] === "legacyPackages")) return parts[2];
	return undefined;
}

/** Attr prefixes that exist as options under home-manager/nixos/nix-darwin configurations. */
export function attrToOptionsQuery(ref: ParsedFlakeRef): string | undefined {
	if (!ref.attrPath) return undefined;
	const hasKnownPrefix = /^(programs|services|nix|boot\.|users|environment|networking|file|home|accounts|security|hardware|virtualisation|powerManagement|systemd|programs|networking)\./.test(ref.attrPath);
	const endsWithEnable = ref.attrPath.endsWith(".enable");
	return hasKnownPrefix || endsWithEnable ? ref.attrPath : undefined;
}
