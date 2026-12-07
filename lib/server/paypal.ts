import { createClient, type SupabaseClient, type User } from '@supabase/supabase-js';

const env = (globalThis as any).process?.env ?? {};

export const config = {
	supabaseUrl: env.SUPABASE_URL ?? env.PUBLIC_SUPABASE_URL ?? '',
	supabaseAnonKey: env.SUPABASE_ANON_KEY ?? env.PUBLIC_SUPABASE_ANON_KEY ?? '',
	supabaseServiceKey: env.SUPABASE_SERVICE_ROLE_KEY ?? '',
	paypalClientId: env.PAYPAL_CLIENT_ID ?? '',
	paypalClientSecret: env.PAYPAL_CLIENT_SECRET ?? '',
	paypalMode: env.PAYPAL_MODE === 'live' ? 'live' : 'sandbox',
	partnerAttributionId: env.PAYPAL_PARTNER_ATTRIBUTION_ID ?? '',
	webhookId: env.PAYPAL_WEBHOOK_ID ?? '',
	siteUrl: env.PUBLIC_SITE_URL ?? '',
};

export const paypalBase = config.paypalMode === 'live'
	? 'https://api-m.paypal.com'
	: 'https://api-m.sandbox.paypal.com';

export function getBearer(req: any): string {
	const header = req.headers?.authorization ?? req.headers?.Authorization ?? '';
	return typeof header === 'string' ? header.replace(/^Bearer\s+/i, '') : '';
}

export function getSupabaseAdmin(): SupabaseClient {
	if (!config.supabaseUrl || !config.supabaseServiceKey) throw new Error('Falta configurar Supabase en el servidor.');
	return createClient(config.supabaseUrl, config.supabaseServiceKey, {
		auth: { autoRefreshToken: false, persistSession: false },
	});
}

export async function getAuthenticatedUser(token: string): Promise<User | null> {
	if (!token || !config.supabaseUrl || !config.supabaseAnonKey) return null;
	const client = createClient(config.supabaseUrl, config.supabaseAnonKey, {
		auth: { autoRefreshToken: false, persistSession: false },
	});
	const { data, error } = await client.auth.getUser(token);
	return error ? null : data.user;
}

export async function getPayPalAccessToken(): Promise<string> {
	if (!config.paypalClientId || !config.paypalClientSecret) throw new Error('Falta configurar PayPal en el servidor.');
	const credentials = Buffer.from(`${config.paypalClientId}:${config.paypalClientSecret}`).toString('base64');
	const response = await fetch(`${paypalBase}/v1/oauth2/token`, {
		method: 'POST',
		headers: { Authorization: `Basic ${credentials}`, 'Content-Type': 'application/x-www-form-urlencoded' },
		body: 'grant_type=client_credentials',
	});
	const data = await response.json();
	if (!response.ok || !data.access_token) throw new Error('No se pudo autenticar con PayPal.');
	return data.access_token as string;
}

export function json(res: any, status: number, body: Record<string, unknown>): void {
	res.setHeader?.('Cache-Control', 'no-store');
	res.status(status).json(body);
}

export function requestBody(req: any): any {
	if (typeof req.body === 'string') {
		try { return JSON.parse(req.body); } catch { return {}; }
	}
	return req.body && typeof req.body === 'object' ? req.body : {};
}

export function paypalHeaders(accessToken: string): Record<string, string> {
	const headers: Record<string, string> = {
		Authorization: `Bearer ${accessToken}`,
		'Content-Type': 'application/json',
	};
	if (config.partnerAttributionId) headers['PayPal-Partner-Attribution-Id'] = config.partnerAttributionId;
	return headers;
}
