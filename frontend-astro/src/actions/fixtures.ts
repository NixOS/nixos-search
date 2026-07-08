/**
 * Offline fixture dataset (used when no ES_URL is configured).
 * Doc shapes mirror flake-info/src/elastic.rs exactly (schema 48).
 */
import { mapSearchResponse } from "../search/query";
import type { AutocompleteHit, HitSource, SearchHit, SearchResult } from "../search/types";

const fixtures: SearchHit[] = [
	{ type: "package", score: 9.2, pkg: {
		type: "package", attr_name: "hello", pname: "hello", pversion: "2.12.2",
		outputs: ["out"], default_output: "out", programs: ["hello"], mainProgram: "hello",
		description: "A program that produces a familiar, friendly greeting",
		longDescription: "The GNU hello program produces a familiar, friendly greeting. It allows non-English speakers to print “Hello, world!” too.",
		licenses: [{ fullName: "GNU General Public License v3.0 or later", shortName: "gpl3Plus", spdxId: "GPL-3.0-or-later", url: "https://spdx.org/licenses/GPL-3.0-or-later.html" }],
		licenseExpression: null, maintainers: [{ name: "jtojnar", email: "jan@jtojnar.cz", github: "jtojnar" }],
		teams: [{ members: [], scope: null, shortName: "teams.glue", githubTeams: [] }],
		platforms: ["aarch64-linux", "x86_64-linux", "aarch64-darwin"], position: "pkgs/applications/misc/hello/default.nix:17",
		homepage: ["https://www.gnu.org/software/hello/manual/"], system: "x86_64-linux",
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" }, flake_source: { type: "git", url: "github:NixOS/nixpkgs" },
	} },
	{ type: "package", score: 8.4, pkg: {
		type: "package", attr_name: "neovim", pname: "neovim", pversion: "0.11.4",
		outputs: ["out", "man"], default_output: "out", programs: ["nvim"], mainProgram: "nvim",
		description: "Vim text editor fork focused on extensibility and agility",
		longDescription: "Neovim is a refactor, and sometimes redactor, in the tradition of Vim. It is not a rewrite but a continuation and extension of Vim.",
		licenses: [{ fullName: "Apache License 2.0", shortName: "asl20", spdxId: "Apache-2.0", url: "https://apache.org/licenses/LICENSE-2.0" }],
		licenseExpression: null, maintainers: [{ name: "rtlech", email: "", github: "rtlsd" }],
		teams: [{ members: [], scope: null, shortName: "teams.neovim", githubTeams: ["neovim"] }],
		platforms: ["aarch64-linux", "x86_64-linux", "aarch64-darwin", "x86_64-darwin"], position: "pkgs/applications/editors/neovim/default.nix:126",
		homepage: ["https://neovim.io/"], system: "x86_64-linux",
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" },
	} },
	{ type: "package", score: 7.9, pkg: {
		type: "package", attr_name: "discord", pname: "discord", pversion: "0.20.2",
		outputs: ["out"], default_output: "out", programs: ["discord"], mainProgram: "discord",
		description: "All-in-one cross-platform voice and text chat for gamers",
		longDescription: "Discord is a free voice and text chat client for gamers and non-gamers alike.",
		licenses: [{ fullName: "Unfree redistributable license", shortName: "unfreeRedistributable", spdxId: null, url: null }],
		licenseExpression: null, maintainers: [{ name: "kavika", email: "", github: "kavika" }],
		teams: [{ members: [], scope: null, shortName: "teams.glue", githubTeams: [] }],
		platforms: ["aarch64-linux", "x86_64-linux"], position: "pkgs/applications/networking/instant-messengers/discord/default.nix:80",
		homepage: ["https://discord.com/"], system: "x86_64-linux",
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" },
	} },
	{ type: "package", score: 7.1, pkg: {
		type: "package", attr_name: "hello-wayland", pname: "hello-wayland", pversion: "1.0.8",
		outputs: ["out"], default_output: "out", programs: ["hello-wayland"], mainProgram: "hello-wayland",
		description: "A minimal Wayland client to print a greeting",
		longDescription: "hello-wayland is a minimal Wayland client, mainly used to test compositors.",
		licenses: [{ fullName: "MIT License", shortName: "mit", spdxId: "MIT", url: "https://spdx.org/licenses/MIT.html" }],
		licenseExpression: null, maintainers: [{ name: "iheb", email: "", github: "ihebachchi" }],
		teams: [{ members: [], scope: null, shortName: "teams.glue", githubTeams: [] }],
		platforms: ["aarch64-linux", "x86_64-linux"], position: "pkgs/applications/misc/hello-wayland/default.nix:18",
		homepage: ["https://git.sr.ht/~bl4ckb0ne/hello-wayland/"], system: "x86_64-linux",
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" },
	} },
	{ type: "app", score: 6.4, pkg: {
		type: "app", attr_name: "nix-output-monitor", pname: "nix-output-monitor", pversion: "2.2.1",
		outputs: ["out"], default_output: "out", programs: ["nom"], mainProgram: "nom",
		description: "Attempts to answer your question about why Nix builds are so slow",
		longDescription: "Monitor the output of nix build in a more useful way.",
		licenses: [{ fullName: "AGPL-3.0-only", shortName: "agpl3Only", spdxId: "AGPL-3.0-only", url: null }],
		licenseExpression: null, maintainers: [{ name: "maralorn", email: "mail@maralorn.de", github: "maralorn" }],
		teams: [{ members: [], scope: null, shortName: "teams.glue", githubTeams: [] }],
		platforms: ["aarch64-linux", "x86_64-linux"], position: "pkgs/tools/package-management/nix-output-monitor/default.nix:20",
		homepage: ["https://github.com/maralorn/nix-output-monitor"], system: "x86_64-linux",
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" },
	} },
	{ type: "option", score: 8.8, opt: {
		type: "option", option_name: "programs.discord.enable", option_description: "Whether to enable Discord chat client.",
		option_type: "boolean", option_default: "false", option_example: "```nix\nprograms.discord.enable = true;\n```",
		option_source: "./nixos/modules/programs/discord.nix", option_flake: null,
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" }, revision: "415d0e9a0c4a25c0bdfb7cbe99b90c96e1a5ee37",
	} },
	{ type: "option", score: 8.7, opt: {
		type: "option", option_name: "programs.git.enable", option_description: "Whether to enable Git configuration for the current user.",
		option_type: "boolean", option_default: "false", option_example: "```nix\nprograms.git.enable = true;\n```",
		option_source: "./nixos/modules/programs/git.nix", option_flake: null,
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" },
	} },
	{ type: "option", score: 8.2, opt: {
		type: "option", option_name: "services.tailscale.enable", option_description: "Whether to enable the Tailscale VPN service. This daemon connects your machine to a Tailscale tailnet.",
		option_type: "boolean", option_default: "false", option_example: "```nix\nservices.tailscale.enable = true;\n```",
		option_source: "./nixos/modules/services/networking/tailscale.nix", option_flake: null,
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection", flake_resolved: { type: "github", owner: "NixOS", repo: "nixpkgs" },
	} },
	{ type: "home-manager-option", score: 8.6, opt: {
		type: "home-manager-option", option_name: "programs.discord.enable",
		option_description: "Whether to enable Discord. Adds the Discord client to your Home-Manager user package set.",
		option_type: "boolean", option_default: "false",
		option_example: "```nix\nprograms.discord.enable = true;\n```",
		option_source: "./modules/discord.nix", option_flake: null,
		flake_name: "home-manager", flake_description: "Nix User Environment Manager", flake_resolved: { type: "github", owner: "nix-community", repo: "home-manager" },
	} },
	{ type: "darwin-option", score: 7.7, opt: {
		type: "darwin-option", option_name: "programs.zsh.enable",
		option_description: "Whether to enable zsh and login shell configuration for Darwin users.",
		option_type: "boolean", option_default: "false",
		option_example: "```nix\nprograms.zsh.enable = true;\n```",
		option_source: "./modules/programs/zsh/default.nix", option_flake: null,
		flake_name: "nix-darwin", flake_description: "Nix configuration for macOS systems", flake_resolved: { type: "github", owner: "nix-darwin", repo: "nix-darwin" },
	} },
	{ type: "function", score: 8.8, fn: {
		type: "function", function_name: "toLower", function_scope: "lib.strings", function_signature: "toLower :: string -> string",
		function_description: "Lower-case ASCII string conversion.", function_lib_source: "pkgs/lib/strings.nix",
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection",
	} },
	{ type: "function", score: 8.2, fn: {
		type: "function", function_name: "genAttrs", function_scope: "lib.attrsets", function_signature: "genAttrs :: [ string ] -> (string -> a) -> attrset",
		function_description: "Takes a list of attribute names and a function to build each attribute value.", function_lib_source: "pkgs/lib/attrsets.nix",
		flake_name: "nixpkgs", flake_description: "The Nix Packages collection",
	} },
];

/** Content-collection documentation entries ship in src/content/docs. */
const docFixtures: SearchHit[] = [
	{ type: "documentation", score: 7.4, doc:
		{ type: "documentation", doc_title: "NixOS Manual: Services", doc_description: "Configuring NixOS services for your system.", doc_link: "https://nixos.org/manual/nixos/stable/#sec-services", doc_flake_ref: { type: "github", owner: "NixOS", repo: "nixpkgs" } } },
];

const coalesced: SearchHit[] = [...fixtures, ...docFixtures];

interface FixtureRequest {
	query: string;
	channel?: string;
	scope?: string;
	repo?: string;
	from?: number;
	size?: number;
}

interface ScoringSummary {
	score: number;
	typed: SearchHit;
}

/** Scores fixtures lexically the way the ES analyzer's edge tokens would. */
function scoreFixture(hit: SearchHit, request: FixtureRequest, types: string[] | null): ScoringSummary | null {
	if (types && !types.includes(hit.type)) return null;
	if (request.repo) {
		const source = hit.pkg?.flake_resolved ?? hit.opt?.flake_resolved ?? hit.doc?.doc_flake_ref;
		if (!source) return null;
		const repoStr = source.owner && source.repo ? `${source.owner}/${source.repo}` : source.url ?? "";
		if (!repoStr.toLowerCase().includes(request.repo.toLowerCase())) return null;
	}
	const positiveWords = request.query.toLowerCase().split(/\s+/).filter((word) => word && !word.startsWith("-"));
	const negativeWords = request.query.toLowerCase().split(/\s+/).filter((word) => word.startsWith("-") && word.length > 1).map((word) => word.slice(1));
	const label = hit.pkg?.attr_name ?? hit.opt?.option_name ?? hit.fn?.function_name ?? hit.doc?.doc_title ?? "";
	const description = hit.pkg?.description ?? hit.opt?.option_description ?? hit.fn?.function_description ?? hit.doc?.doc_description ?? "";
	let score = 0;
	for (const word of positiveWords) {
		if (label.toLowerCase() === word) score += 10;
		else if (label.toLowerCase().startsWith(word)) score += 6;
		else if (label.toLowerCase().includes(word)) score += 4;
		else if (description.toLowerCase().includes(word)) score += 1.3;
		else if (JSON.stringify(hit).toLowerCase().includes(word)) score += 0.5;
		else return null;
	}
	for (const word of negativeWords) {
		if (JSON.stringify(hit).toLowerCase().includes(word)) return null;
	}
	return { score, typed: hit };
}

function sortFixtures(scored: ScoringSummary[], sort?: string): ScoringSummary[] {
	if (sort === "alphabetically-ascending" || sort === "alphabetically-descending") {
		const dir = sort === "alphabetically-ascending" ? 1 : -1;
		const labelOf = (entry: SearchHit) => entry.pkg?.attr_name ?? entry.opt?.option_name ?? entry.fn?.function_name ?? entry.doc?.doc_title ?? "";
		return [...scored].sort((a, b) => labelOf(a.typed).localeCompare(labelOf(b.typed)) * dir || a.score - b.score);
	}
	return [...scored].sort((a, b) => b.score - a.score);
}

export function fixtureSearch(request: FixtureRequest, types: string[] | null, sort?: string): SearchResult {
	const scored = coalesced.map((hit) => scoreFixture(hit, request, types)).filter((entry): entry is ScoringSummary => entry !== null);
	const ordered = sortFixtures(scored, sort);
	const from = request.from ?? 0;
	const size = request.size ?? 50;
	const page = ordered.slice(from, from + size);
	const countsByType: Record<string, number> = {};
	for (const entry of ordered) countsByType[entry.typed.type] = (countsByType[entry.typed.type] ?? 0) + 1;

	return mapSearchResponse({
		hits: {
			hits: page.map((entry) => ({ _score: entry.score, _source: entry.typed.pkg ?? entry.typed.opt ?? entry.typed.fn ?? entry.typed.doc ?? {} })),
			total: { value: ordered.length },
		},
		aggregations: { types: { buckets: Object.entries(countsByType).map(([key, doc_count]) => ({ key, doc_count })) } },
	});
}

const AUTOCOMPLETE_LIMIT = 6;

export function fixtureAutocomplete(request: FixtureRequest, types: string[] | null): AutocompleteHit[] {
	const scored = coalesced.map((hit) => scoreFixture(hit, { ...request, from: 0 }, types)).filter((entry): entry is ScoringSummary => entry !== null);
	return sortFixtures(scored)
		.slice(0, AUTOCOMPLETE_LIMIT)
		.map((entry): AutocompleteHit => {
			const hit = entry.typed;
			const source = hit.pkg?.flake_resolved ?? hit.opt?.flake_resolved ?? hit.doc?.doc_flake_ref;
			return {
				type: hit.type,
				name: hit.pkg?.attr_name ?? hit.opt?.option_name ?? hit.fn?.function_name ?? hit.doc?.doc_title ?? "",
				repo: source?.owner && source?.repo ? `${source.owner}/${source.repo}` : source?.url ? String(source.url) : undefined,
				description: hit.pkg?.description ?? hit.opt?.option_description ?? hit.fn?.function_description ?? hit.doc?.doc_description ?? null,
			};
		});
}

export function fixtureItem(name: string, type: string): { item: Pick<SearchHit, "pkg" | "opt" | "fn">; related: HitSource[] } | null {
	const exact = coalesced.find((hit) => {
		const hitName = hit.pkg?.attr_name ?? hit.opt?.option_name ?? hit.fn?.function_name;
		const hitType = hit.pkg?.type ?? hit.opt?.type ?? hit.fn?.type;
		return hitName === name && hitType === type;
	});
	if (!exact) return null;
	return { item: { pkg: exact.pkg, opt: exact.opt, fn: exact.fn }, related: [] };
}

