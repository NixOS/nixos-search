import { defineLiveCollection } from "astro:content";
import { elasticSearchLoader } from "./loaders";
import { z } from "astro/zod";
import { } from 'astro:env/server';

// TODO(eveeifyeve): remove once home-manager-option and darwin-option is converted to use flake ref attribute sets.
// const ES_Types = 

// The ES types to make it compatible with the new frontend.
// TODO(eveeifyeve): remove once home-manager-option and darwin-option is converted to use flake ref attribute sets.
// function convertTypeToDisplayType(type: string ) {
//
// 	if (type: 
// }

const createOptionSchema = (typeLiteral: 'option' | 'home-manager-option' | 'darwin-option') => {
	return z.object({
		type: z.literal(typeLiteral),
		title: z.string(),
		option_name: z.string(),
	}).transform((data) => ({
		...data,
		displayType: '',  //TODO.
		displayUrl: '' //TODO. 
	}));
};

const nixosElasticInstance = defineLiveCollection({
	loader: elasticSearchLoader({
		url: "https://search.nixos.org/backend",
		username: '',
		password: '',
	}),
	schema: z.discriminatedUnion('type', [
		// Packages
		z.object({
			type: z.literal('package'),
		}).transform((data) => ({
			...data,
			displayType: '',
			displayUrl: ''
		})),

		// Options
		// TODO(eveeifyeve): remove home-manager-option and darwin-option types once it's converted.
		createOptionSchema('option'),
		createOptionSchema('home-manager-option'),
		createOptionSchema('darwin-option'),

		//TODO(eveeifyeve): add functions support
		// z.object({
		// 	type: z.literal('functions')
		// })
	])
})

export const collections = { nixosElasticInstance };
