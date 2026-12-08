import { sveltekit } from '@sveltejs/kit/vite';
import { defineConfig } from 'vite';
import adapter from '@sveltejs/adapter-vercel';
import { cpSync, existsSync, mkdirSync } from 'node:fs';
import { resolve } from 'node:path';

export default defineConfig({
	envPrefix: ['VITE_', 'PUBLIC_'],
	plugins: [sveltekit({ adapter: process.env.VERCEL ? adapter() : undefined })],
	// SvelteKit 3's adapter-vercel currently omits the configured static assets
	// directory; copy public assets into the Vercel static output after adapting.
	closeBundle() {
		if (!process.env.VERCEL) return;
		const source = resolve('public');
		const destination = resolve('.vercel/output/static');
		if (existsSync(source)) {
			mkdirSync(destination, { recursive: true });
			cpSync(source, destination, { recursive: true });
		}
	},
});
