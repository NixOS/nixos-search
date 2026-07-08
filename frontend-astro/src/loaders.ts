import type { LiveLoader } from 'astro/loaders';

// TODO: use an api key instead.
export function elasticSearchLoader(config: { url: string, username: string, password: string }): LiveLoader {
	return {
		name: 'elasticsearch-loader',
		loadCollection: async ({ filter }) => {
			//TODO: implement
			return {
				error: new Error('unimplemented', { cause: true })
			}
		},
		loadEntry: async ({ filter }) => {
			//TODO: implement
			return {
				error: new Error('unimplemented', { cause: true })
			}
		},
	}
}
