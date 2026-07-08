import tailwindcss from "@tailwindcss/vite";
import { defineConfig } from "astro/config";
import sitemap from "@astrojs/sitemap";
import Icons from 'unplugin-icons/vite'
import svelte from "@astrojs/svelte";

import netlify from "@astrojs/netlify";

const nixosChannels: string[] = (() => {
	try {
		const parsed = JSON.parse(process.env.NIXOS_CHANNELS ?? "");
		if (Array.isArray(parsed) && parsed.every((value) => typeof value === "string")) return parsed;
	} catch {
		// fall through to default
	}
	return ["26.05", "unstable"];
})();

export default defineConfig({
  integrations: [sitemap(), svelte()],

  vite: {
		// Channels come from flake.nix#nixosChannels when built with
		// NIXOS_CHANNELS; npm-only builds use the default list from version.nix.
      plugins: [tailwindcss(), Icons({
          compiler: "astro"
      })],
      define: { "__NIXOS_CHANNELS__": JSON.stringify(nixosChannels) },
	},

  adapter: netlify(),
});
