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
		}
		return json({ received: true }, { headers: { 'Cache-Control': 'no-store' } });
	} catch (error) {
		console.error('PayPal webhook failed', error);
		return json({ error: 'No se pudo procesar el webhook.' }, { status: 400 });
	}
};
