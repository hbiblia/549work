import { createClient, type SupabaseClient, type User } from '@supabase/supabase-js';

const runtimeEnv = (globalThis as any).process?.env ?? {};

export const config = {
	supabaseUrl: runtimeEnv.SUPABASE_URL ?? runtimeEnv.PUBLIC_SUPABASE_URL ?? import.meta.env.PUBLIC_SUPABASE_URL ?? '',
	supabaseAnonKey: runtimeEnv.SUPABASE_ANON_KEY ?? runtimeEnv.PUBLIC_SUPABASE_ANON_KEY ?? import.meta.env.PUBLIC_SUPABASE_ANON_KEY ?? '',
	supabaseServiceKey: runtimeEnv.SUPABASE_SERVICE_ROLE_KEY ?? '',
	paypalClientId: runtimeEnv.PAYPAL_CLIENT_ID ?? '',
	paypalClientSecret: runtimeEnv.PAYPAL_CLIENT_SECRET ?? '',
	paypalMode: runtimeEnv.PAYPAL_MODE === 'live' ? 'live' : 'sandbox',
	partnerAttributionId: runtimeEnv.PAYPAL_PARTNER_ATTRIBUTION_ID ?? '',
	partnerMerchantId: runtimeEnv.PAYPAL_PARTNER_MERCHANT_ID ?? '',
	webhookId: runtimeEnv.PAYPAL_WEBHOOK_ID ?? '',
	siteUrl: runtimeEnv.PUBLIC_SITE_URL ?? import.meta.env.PUBLIC_SITE_URL ?? '',
};
export const paypalBase = config.paypalMode === 'live' ? 'https://api-m.paypal.com' : 'https://api-m.sandbox.paypal.com';

export function getSupabaseAdmin(): SupabaseClient {
	if (!config.supabaseUrl || !config.supabaseServiceKey) throw new Error('Falta configurar Supabase en el servidor.');
	return createClient(config.supabaseUrl, config.supabaseServiceKey, { auth: { autoRefreshToken: false, persistSession: false } });
}
export async function getAuthenticatedUser(token: string): Promise<User | null> {
	if (!token || !config.supabaseUrl || !config.supabaseAnonKey) return null;
	const client = createClient(config.supabaseUrl, config.supabaseAnonKey, { auth: { autoRefreshToken: false, persistSession: false } });
	const { data, error } = await client.auth.getUser(token);
	return error ? null : data.user;
}
export async function getPayPalAccessToken(): Promise<string> {
	if (!config.paypalClientId || !config.paypalClientSecret) throw new Error('Falta configurar PayPal en el servidor.');
	const credentials = Buffer.from(`${config.paypalClientId}:${config.paypalClientSecret}`).toString('base64');
	const response = await fetch(`${paypalBase}/v1/oauth2/token`, { method:'POST', headers:{ Authorization:`Basic ${credentials}`, 'Content-Type':'application/x-www-form-urlencoded' }, body:'grant_type=client_credentials' });
	const data = await response.json();
	if (!response.ok || !data.access_token) throw new Error('No se pudo autenticar con PayPal.');
	return data.access_token as string;
}
export function paypalHeaders(accessToken: string): Record<string,string> {
	const headers: Record<string,string> = { Authorization:`Bearer ${accessToken}`, 'Content-Type':'application/json' };
	if (config.partnerAttributionId) headers['PayPal-Partner-Attribution-Id'] = config.partnerAttributionId;
	return headers;
}
