import { json } from '@sveltejs/kit';
import { config, getAuthenticatedUser, getPayPalAccessToken, getSupabaseAdmin, paypalBase, paypalHeaders } from '../../../../../lib/server/paypal';

export const POST = async ({ request }: { request: Request }) => {
	try {
		const user = await getAuthenticatedUser((request.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, ''));
		if (!user) return json({ error: 'Inicia sesión para verificar tu cuenta PayPal.' }, { status: 401 });
		if (user.email?.trim().toLowerCase() !== 'hbiblia@gmail.com') {
			return json({ error: 'Solo la cuenta administradora puede conectar el PayPal receptor.' }, { status: 403 });
		}
		if (!config.partnerMerchantId) {
			return json({ error: 'Falta configurar PAYPAL_PARTNER_MERCHANT_ID en Vercel.' }, { status: 503 });
		}
		const body = await request.json().catch(() => ({}));
		const trackingId = typeof body.merchantId === 'string' ? body.merchantId : '';
		const sellerMerchantId = typeof body.merchantIdInPayPal === 'string' ? body.merchantIdInPayPal : '';
		if (trackingId !== user.id || !/^[A-Za-z0-9_-]{5,64}$/.test(sellerMerchantId)) {
			return json({ error: 'PayPal devolvió datos de conexión no válidos. Inicia de nuevo el proceso.' }, { status: 400 });
		}
		const callbackGranted = body.permissionsGranted === 'true' && body.consentStatus === 'true';
		const accessToken = await getPayPalAccessToken();
		const statusResponse = await fetch(
			`${paypalBase}/v1/customer/partners/${encodeURIComponent(config.partnerMerchantId)}/merchant-integrations/${encodeURIComponent(sellerMerchantId)}`,
			{ headers: paypalHeaders(accessToken) },
		);
		const merchant = await statusResponse.json().catch(() => ({}));
		if (!statusResponse.ok) {
			console.error('PayPal merchant status lookup failed', merchant);
			return json({ error: 'No se pudo verificar la cuenta en PayPal. Intenta conectar de nuevo.' }, { status: 502 });
		}
		if (merchant.tracking_id && merchant.tracking_id !== user.id) {
			return json({ error: 'La cuenta PayPal no coincide con el proceso de conexión iniciado.' }, { status: 403 });
		}

		const ready = callbackGranted && merchant.payments_receivable === true && merchant.primary_email_confirmed === true;
		const { error } = await getSupabaseAdmin().from('marketplace_profiles').update({
			paypal_merchant_id: sellerMerchantId,
			paypal_onboarded: ready,
		}).eq('user_id', user.id);
		if (error) {
			console.error('Could not save PayPal merchant status', error);
			return json({ error: 'PayPal se verificó, pero no se pudo guardar el estado en 549Work.' }, { status: 500 });
		}
		if (!ready) {
			return json({
				connected: false,
				error: 'La cuenta aún no está lista: completa el consentimiento, confirma el correo de PayPal y habilita la recepción de pagos.',
			}, { status: 409 });
		}
		return json({ connected: true }, { headers: { 'Cache-Control': 'no-store' } });
	} catch (error) {
		console.error('PayPal onboarding completion failed', error);
		return json({ error: error instanceof Error ? error.message : 'No se pudo verificar la cuenta PayPal.' }, { status: 500 });
	}
};
