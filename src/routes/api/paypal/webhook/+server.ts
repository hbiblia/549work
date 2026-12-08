import { json } from '@sveltejs/kit';
import { config, getPayPalAccessToken, getSupabaseAdmin, paypalBase, paypalHeaders } from '../../../../lib/server/paypal';

export const POST = async ({ request }: { request: Request }) => {
	if (!config.webhookId) return json({ error: 'Webhook de PayPal sin configurar.' }, { status: 503 });
	try {
		const raw = await request.text();
		const event = JSON.parse(raw);
		const headers = request.headers;
		const accessToken = await getPayPalAccessToken();
		const verifyResponse = await fetch(`${paypalBase}/v1/notifications/verify-webhook-signature`, {
			method: 'POST', headers: paypalHeaders(accessToken),
			body: JSON.stringify({
				auth_algo: headers.get('paypal-auth-algo') ?? '',
				cert_url: headers.get('paypal-cert-url') ?? '',
				transmission_id: headers.get('paypal-transmission-id') ?? '',
				transmission_sig: headers.get('paypal-transmission-sig') ?? '',
				transmission_time: headers.get('paypal-transmission-time') ?? '',
				webhook_id: config.webhookId, webhook_event: event,
			}),
		});
		const verification = await verifyResponse.json();
		if (!verifyResponse.ok || verification.verification_status !== 'SUCCESS') return json({ error: 'Firma de webhook no válida.' }, { status: 400 });
		if (event.event_type === 'PAYMENT.CAPTURE.COMPLETED') {
			const resource = event.resource ?? {};
			const orderId = resource.supplementary_data?.related_ids?.order_id;
			if (!orderId || !resource.id || !resource.amount?.value || !resource.amount?.currency_code) return json({ error: 'Evento de captura incompleto.' }, { status: 400 });
			const { error } = await getSupabaseAdmin().rpc('record_paypal_capture', {
				p_order_id: String(orderId), p_capture_id: String(resource.id),
				p_amount: Number(resource.amount.value), p_currency: String(resource.amount.currency_code),
			});
			if (error) {
				console.error('PayPal webhook could not update project', error);
				return json({ error: 'No se pudo aplicar el pago al proyecto.' }, { status: 500 });
			}
		} else if (event.event_type === 'MERCHANT.ONBOARDING.COMPLETED') {
			const resource = event.resource ?? {};
			const sellerMerchantId = String(resource.merchant_id ?? '');
			const trackingId = String(resource.tracking_id ?? '');
			if (sellerMerchantId && trackingId) {
				if (!config.partnerMerchantId) return json({ error: 'Falta configurar PAYPAL_PARTNER_MERCHANT_ID.' }, { status: 503 });
				const statusResponse = await fetch(
					`${paypalBase}/v1/customer/partners/${encodeURIComponent(config.partnerMerchantId)}/merchant-integrations/${encodeURIComponent(sellerMerchantId)}`,
					{ headers: paypalHeaders(accessToken) },
				);
				const merchant = await statusResponse.json();
				if (!statusResponse.ok) {
					console.error('PayPal onboarding webhook status lookup failed', merchant);
					return json({ error: 'No se pudo verificar el onboarding del vendedor.' }, { status: 502 });
				}
				if (merchant.tracking_id === trackingId && merchant.payments_receivable === true && merchant.primary_email_confirmed === true) {
					const { error } = await getSupabaseAdmin().from('marketplace_profiles')
						.update({ paypal_merchant_id: sellerMerchantId, paypal_onboarded: true })
						.eq('user_id', trackingId);
					if (error) {
						console.error('PayPal onboarding webhook could not update seller', error);
						return json({ error: 'No se pudo guardar el onboarding del vendedor.' }, { status: 500 });
					}
				}
			}
		} else if (event.event_type === 'MERCHANT.PARTNER-CONSENT.REVOKED') {
			const sellerMerchantId = String(event.resource?.merchant_id ?? '');
			if (sellerMerchantId) {
				const { error } = await getSupabaseAdmin().from('marketplace_profiles')
					.update({ paypal_onboarded: false })
					.eq('paypal_merchant_id', sellerMerchantId);
				if (error) {
					console.error('PayPal consent-revoked webhook could not update seller', error);
					return json({ error: 'No se pudo actualizar el estado del vendedor.' }, { status: 500 });
				}
			}
		}
		return json({ received: true }, { headers: { 'Cache-Control': 'no-store' } });
	} catch (error) {
		console.error('PayPal webhook failed', error);
		return json({ error: 'No se pudo procesar el webhook.' }, { status: 400 });
	}
};
