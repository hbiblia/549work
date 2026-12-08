import { sveltekit } from '@sveltejs/kit/vite';
import { defineConfig } from 'vite';
import adapter from '@sveltejs/adapter-vercel';

export default defineConfig({
	envPrefix: ['VITE_', 'PUBLIC_'],
	plugins: [sveltekit({ adapter: process.env.VERCEL ? adapter() : undefined })],
});
