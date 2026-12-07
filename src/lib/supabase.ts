import { createClient, type SupabaseClient } from '@supabase/supabase-js';

const url = import.meta.env.PUBLIC_SUPABASE_URL;
const key = import.meta.env.PUBLIC_SUPABASE_ANON_KEY;

declare global {
	interface Window {
		__549workSupabase?: SupabaseClient;
	}
}

// Keep one browser client across route changes to prevent competing refreshes.
export const supabase: SupabaseClient | null = url && key
	? (typeof window === 'undefined' ? createClient(url, key) : (window.__549workSupabase ??= createClient(url, key)))
	: null;
