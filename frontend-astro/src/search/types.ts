/**
 * Search data model — discriminator unions over the merged per-channel index
 * documented in flake-info/src/elastic.rs (schema 48). Field names must match
 * the ES mapping exactly; the UI consumes only these shapes.
 */

export type SearchTypeValue = "package" | "option" | "home-manager-option" | "darwin-option" | "app" | "service" | "function" | "documentation";

export type SearchSort = "best-match" | "alphabetically-ascending" | "alphabetically-descending";

/**
 * The four user-facing scopes (search.nixos.org: packages/options; this adds
 * functions/documentation). "all" searches everything in scope.
 */
export type SearchScope = "all" | "package" | "option" | "function" | "documentation";

export type SearchChannel = "unstable" | "26.05" | (string & {});

export interface FlakeRefFragment {
	type: string;
	owner?: string;
	repo?: string;
	url?: string;
}

/** `package_license` entries per mapping. */
export interface PackageLicense {
	fullName?: string | null;
	shortName?: string | null;
	spdxId?: string | null;
	url?: string | null;
}

/** Legacy license-expression tree (package_license_expression). */
export type LicenseExpression =
	| ({ kind: "leaf" } & PackageLicense)
	| { kind: "and" | "or"; licenses: LicenseExpression[] }
	| { kind: "plus"; license: LicenseExpression }
	| { kind: "with"; license: LicenseExpression; exception: string };

export interface Maintainer {
	name?: string | null;
	email?: string | null;
	github?: string | null;
}

export interface PackageTeam {
	members?: Maintainer[] | null;
	scope?: string | null;
	shortName: string;
	githubTeams?: string[] | null;
}

export interface PackageSource {
	type: SearchTypeValue & ("package" | "app");
	attr_name: string;
	pname: string;
	pversion: string;
	outputs: string[];
	default_output?: string | null;
	programs: string[];
	mainProgram?: string | null;
	description?: string | null;
	longDescription?: string | null;
	licenses: PackageLicense[];
	licenseExpression?: LicenseExpression | null;
	maintainers: Maintainer[];
	teams: PackageTeam[];
	platforms: string[];
	position?: string | null;
	homepage: string[];
	system: string;
	flake_name?: string;
	flake_description?: string;
	flake_resolved?: FlakeRefFragment | null;
	flake_source?: FlakeRefFragment | null;
	modular_services?: string[];
}

export interface OptionSource {
	type: SearchTypeValue & ("option" | "home-manager-option" | "darwin-option");
	option_name: string;
	option_description?: string | null;
	option_type?: string | null;
	option_default?: string | null;
	option_example?: string | null;
	option_source?: string | null;
	option_flake?: string[] | null;
	flake_name?: string;
	flake_description?: string;
	flake_resolved?: FlakeRefFragment | null;
	revision?: string | null;
	service_package?: string | null;
	service_module?: string | null;
	service_packages?: string[];
}

/** Function entries are a Nix-ecosystem addition: no upstream mapping exists
 * yet, so the field scheme is ours and lives behind an env-configured index
 * (`ES_FUNCTIONS_INDEX`). Doc shape is mirrored in the local fixtures. */
export interface FunctionSource {
	type: "function";
	function_name: string;
	function_scope: string;
	function_signature?: string | null;
	function_description?: string | null;
	function_lib_source?: string | null;
	flake_name?: string;
	flake_description?: string;
	flake_resolved?: FlakeRefFragment | null;
}

export interface DocumentationSource {
	type: "documentation";
	doc_title: string;
	doc_description?: string | null;
	doc_link: string;
	doc_flake_ref?: FlakeRefFragment | null;
}

/** One documentation-searchable entry (content collection docs glob). */
export interface DocumentationEntry {
	title: string;
	description: string | null;
	link: string;
	ref?: FlakeRefFragment;
}

export type HitSource = PackageSource | OptionSource | FunctionSource | DocumentationSource;

export interface SearchHit {
	type: SearchTypeValue;
	score: number;
	pkg?: PackageSource;
	opt?: OptionSource;
	fn?: FunctionSource;
	doc?: DocumentationSource;
}

export interface Bucket {
	name: string;
	docCount: number;
}

export interface SearchResult {
	total: number;
	hits: SearchHit[];
	buckets: Record<string, Bucket[]>;
}

export interface SearchRequest {
	query: string;
	channel: SearchChannel;
	scope: SearchScope;
	/** typed chips: repo:<owner/repo> etc. applied server-side */
	repo?: string;
	from?: number;
	size?: number;
}

export interface AutocompleteRequest {
	query: string;
	channel: SearchChannel;
	scope: SearchScope;
	repo?: string;
}

export interface AutocompleteHit {
	type: SearchTypeValue;
	name: string;
	repo?: string;
	channel?: SearchChannel;
	description?: string | null;
}
