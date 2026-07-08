import { defineCollection } from 'astro:content';
import { glob, file } from 'astro/loaders';
import { z } from 'astro/zod';

// TODO: make a documentation type in ES and remove this.
const docs = defineCollection({
	loader: glob({ base: './src/content/docs', pattern: '*.json' }),
	schema: z.object({
		content: z.string().optional(),
		link: z.string().optional(),
		flake_ref: z.json(),
		desc: z.string()
	})
})

// TODO: Ideally we eventually want something like a flake_ref attr in es that we can parse into this.
const elastic_compat = defineCollection({
	loader: file('./src/content/compat.json'),
	schema: z.object({
		slug: z.enum(["options", "packages", "home-manager-options", "darwin-options"]),
		type: z.enum(["options", "packages"]),
		indicie_set: z.enum(["unstable", "26.05"]),
		flake_ref: z.json(),
	})
})

export const collections = { elastic_compat, docs };
