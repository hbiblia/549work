import {
	config as paypalConfig, getPayPalAccessToken, getSupabaseAdmin, json, paypalBase, paypalHeaders,
} from '../../lib/server/paypal';

export const config = { api: { bodyParser: false } };

async function readRawBody(req: any): Promise<string> {
	if (typeof req.body === 'string') return req.body;
	if (req.body && typeof req.body === 'object') return JSON.stringify(req.body);
	const chunks: Uint8Array[] = [];
	for await (const chunk of req) chunks.push(typeof chunk === 'string' ? new TextEncoder().encode(chunk) : chunk);
	return new TextDecoder().decode(Buffer.concat(chunks));
}

export default async function handler(req: any, res: any) {
	if (req.method !== 'POST') return json(res, 405, { error: 'Método no permitido.' });
	if (!paypalConfig.webhookId) return json(res, 503, { error: 'Webhook de PayPal sin configurar.' });
	try {
		const raw = await readRawBody(req);
		const event = JSON.parse(raw);
		const headers = req.headers ?? {};
		const header = (name: string) => String(headers[name.toLowerCase()] ?? '');
		const accessToken = await getPayPalAccessToken();
		const verifyResponse = await fetch(`${paypalBase}/v1/notifications/verify-webhook-signature`, {
			method: 'POST',
			headers: paypalHeaders(accessToken),
			body: JSON.stringify({
				auth_algo: header('paypal-auth-algo'),
				cert_url: header('paypal-cert-url'),
				transmission_id: header('paypal-transmission-id'),
				transmission_sig: header('paypal-transmission-sig'),
				transmission_time: header('paypal-transmission-time'),
				webhook_id: paypalConfig.webhookId,
				webhook_event: event,
			}),
		});
		const verification = await verifyResponse.json();
		if (!verifyResponse.ok || verification.verification_status !== 'SUCCESS') {
			return json(res, 400, { error: 'Firma de webhook no válida.' });
		}

		if (event.event_type === 'PAYMENT.CAPTURE.COMPLETED') {
			const resource = event.resource ?? {};
			const orderId = resource.supplementary_data?.related_ids?.order_id;
			if (!orderId || !resource.id || !resource.amount?.value || !resource.amount?.currency_code) {
				return json(res, 400, { error: 'Evento de captura incompleto.' });
			}
			const admin = getSupabaseAdmin();
			const { error } = await admin.rpc('record_paypal_capture', {
				p_order_id: String(orderId),
				p_capture_id: String(resource.id),
				p_amount: Number(resource.amount.value),
				p_currency: String(resource.amount.currency_code),
			});
			if (error) {
				console.error('PayPal webhook could not update project', error);
				return json(res, 500, { error: 'No se pudo aplicar el pago al proyecto.' });
			}
		}
		return json(res, 200, { received: true });
	} catch (error) {
		console.error('PayPal webhook failed', error);
		return json(res, 400, { error: 'No se pudo procesar el webhook.' });
	}
}
