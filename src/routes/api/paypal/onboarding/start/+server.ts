import { json } from '@sveltejs/kit';
import { config, getAuthenticatedUser, getPayPalAccessToken, getSupabaseAdmin, paypalBase, paypalHeaders } from '../../../../../lib/server/paypal';

export const POST = async ({ request }: { request: Request }) => {
	try {
		const user = await getAuthenticatedUser((request.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, ''));
		if (!user) return json({ error: 'Inicia sesión para conectar PayPal.' }, { status: 401 });
		if (request.headers.get('content-type')?.includes('application/json')) {
			const body = await request.json().catch(() => ({}));
			if (body.shareDataConsent !== true) return json({ error: 'Debes aceptar el consentimiento para continuar con PayPal.' }, { status: 400 });
		} else {
			return json({ error: 'Solicitud no válida.' }, { status: 400 });
		}
		if (user.email?.trim().toLowerCase() !== 'hbiblia@gmail.com') {
			return json({ error: 'Solo la cuenta administradora puede conectar el PayPal receptor.' }, { status: 403 });
		}
		if (!config.partnerMerchantId) {
			return json({ error: 'Falta configurar PAYPAL_PARTNER_MERCHANT_ID en Vercel.' }, { status: 503 });
		}
		if (!config.siteUrl || !/^https:\/\/[^/]+$/i.test(config.siteUrl)) {
			return json({ error: 'Configura PUBLIC_SITE_URL en Vercel con el dominio HTTPS de 549Work.' }, { status: 503 });
		}

		const accessToken = await getPayPalAccessToken();
		const returnUrl = `${config.siteUrl}/account?view=settings&paypal=return`;
		const response = await fetch(`${paypalBase}/v2/customer/partner-referrals`, {
			method: 'POST',
			headers: paypalHeaders(accessToken),
			body: JSON.stringify({
				tracking_id: user.id,
				partner_config_override: {
					return_url: returnUrl,
					return_url_description: 'Volver a 549Work',
				},
				operations: [{
					operation: 'API_INTEGRATION',
					api_integration_preference: {
						rest_api_integration: {
							integration_method: 'PAYPAL',
							integration_type: 'THIRD_PARTY',
							third_party_details: { features: ['PAYMENT', 'REFUND'] },
						},
					},
				}],
				products: ['EXPRESS_CHECKOUT'],
				legal_consents: [{ type: 'SHARE_DATA_CONSENT', granted: true }],
			}),
		});
		const referral = await response.json().catch(() => ({}));
		const approvalUrl = referral.links?.find((link: { rel: string; href: string }) => link.rel === 'action_url')?.href;
		if (!response.ok || !approvalUrl) {
			console.error('PayPal partner referral failed', referral);
			return json({
				error: 'PayPal no pudo iniciar el onboarding. Verifica que la app y la cuenta estén aprobadas para Partner Referrals.',
			}, { status: 502 });
		}
		return json({ approvalUrl }, { headers: { 'Cache-Control': 'no-store' } });
	} catch (error) {
		console.error('PayPal onboarding start failed', error);
		return json({ error: error instanceof Error ? error.message : 'No se pudo iniciar la conexión con PayPal.' }, { status: 500 });
	}
};
