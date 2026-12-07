import { json } from '@sveltejs/kit';
import {
	config, getAuthenticatedUser, getPayPalAccessToken, getSupabaseAdmin,
	paypalHeaders, paypalBase,
} from '../../../../lib/server/paypal';

export const POST = async ({ request }: { request: Request }) => {
	try {
		const user = await getAuthenticatedUser((request.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, ''));
		if (!user) return json({ error: 'Inicia sesión para continuar.' }, { status: 401, headers: { 'Cache-Control': 'no-store' } });
		const body = await request.json().catch(() => ({}));
		const projectId = body.projectId;
		if (typeof projectId !== 'string' || projectId.length > 50) return json({ error: 'Proyecto no válido.' }, { status: 400 });

		const admin = getSupabaseAdmin();
		const { data: project, error: projectError } = await admin.from('projects')
			.select('id,owner_id,title,budget,currency,status,assigned_professional_id,initial_payment_amount,payment_status')
			.eq('id', projectId).maybeSingle();
		if (projectError || !project) return json({ error: 'No se encontró el proyecto.' }, { status: 404 });
		if (project.owner_id !== user.id) return json({ error: 'Solo el cliente puede pagar este proyecto.' }, { status: 403 });
		if (project.status !== 'awaiting_payment' || project.payment_status !== 'pending') return json({ error: 'Este proyecto no está esperando un pago.' }, { status: 409 });
		const { data: seller, error: sellerError } = await admin.from('marketplace_profiles').select('paypal_merchant_id,paypal_onboarded').eq('user_id', project.assigned_professional_id).maybeSingle();
		if (sellerError || !seller?.paypal_onboarded || !seller.paypal_merchant_id) return json({ error: 'El profesional aún no tiene PayPal habilitado para recibir pagos.' }, { status: 409 });
		const amount = Number(project.initial_payment_amount);
		const currency = String(project.currency).toUpperCase();
		if (!Number.isFinite(amount) || amount <= 0) return json({ error: 'El monto inicial del proyecto no es válido.' }, { status: 409 });
		if (!config.siteUrl || !/^https:\/\/[^/]+$/i.test(config.siteUrl)) return json({ error: 'Falta configurar PUBLIC_SITE_URL en Vercel.' }, { status: 503 });

		const accessToken = await getPayPalAccessToken();
		const { data: activePayment, error: activePaymentError } = await admin.from('project_payments').select('id,paypal_order_id,status').eq('project_id', project.id).in('status', ['created','approved']).maybeSingle();
		if (activePaymentError) return json({ error: 'No se pudo revisar el estado del pago.' }, { status: 500 });
		if (activePayment?.paypal_order_id) {
			if (activePayment.status === 'approved') return json({ error: 'Ya hay un pago aprobado en proceso. Espera la confirmación antes de crear otra orden.' }, { status: 409 });
			const existingResponse = await fetch(`${paypalBase}/v2/checkout/orders/${encodeURIComponent(activePayment.paypal_order_id)}`, { headers: paypalHeaders(accessToken) });
			const existingOrder = await existingResponse.json();
			const existingApprovalUrl = existingOrder.links?.find((link: any) => link.rel === 'payer-action' || link.rel === 'approve')?.href;
			if (existingResponse.ok && existingOrder.status === 'CREATED' && existingApprovalUrl) return json({ orderId: activePayment.paypal_order_id, approvalUrl: existingApprovalUrl, amount, currency });
			if (existingOrder.status === 'COMPLETED') return json({ error: 'PayPal está confirmando el pago. Actualiza “Mis proyectos” en unos momentos.' }, { status: 409 });
			await admin.from('project_payments').update({ status: 'failed' }).eq('id', activePayment.id);
		}
		const response = await fetch(`${paypalBase}/v2/checkout/orders`, {
			method: 'POST',
			headers: { ...paypalHeaders(accessToken), 'PayPal-Request-Id': crypto.randomUUID() },
			body: JSON.stringify({
				intent: 'CAPTURE',
				purchase_units: [{
					reference_id: project.id, custom_id: project.id,
					description: `Pago inicial (${project.initial_payment_amount} ${project.currency}) — ${String(project.title).slice(0, 100)}`,
					amount: { currency_code: currency, value: amount.toFixed(2) },
					payee: { merchant_id: seller.paypal_merchant_id },
				}],
				payment_source: { paypal: { experience_context: {
					user_action: 'PAY_NOW', shipping_preference: 'NO_SHIPPING',
					return_url: `${config.siteUrl}/?payment=approved&project=${encodeURIComponent(project.id)}`,
					cancel_url: `${config.siteUrl}/?payment=cancelled&project=${encodeURIComponent(project.id)}`,
				} } },
			}),
		});
		const order = await response.json();
		if (!response.ok || !order.id) {
			console.error('PayPal create order error', order);
			return json({ error: 'PayPal no pudo crear la orden. Inténtalo de nuevo.' }, { status: 502 });
		}
		const approvalUrl = order.links?.find((link: any) => link.rel === 'payer-action' || link.rel === 'approve')?.href;
		if (!approvalUrl) return json({ error: 'PayPal no devolvió el enlace de aprobación.' }, { status: 502 });
		const { error: insertError } = await admin.from('project_payments').insert({
			project_id: project.id, paypal_order_id: order.id, payer_id: user.id,
			payee_merchant_id: seller.paypal_merchant_id, amount, currency, status: 'created',
		});
		if (insertError) {
			console.error('Unable to record PayPal order', insertError);
			return json({ error: 'No se pudo guardar el estado del pago.' }, { status: 500 });
		}
		return json({ orderId: order.id, approvalUrl, amount, currency }, { headers: { 'Cache-Control': 'no-store' } });
	} catch (error) {
		console.error('PayPal create order failed', error);
		return json({ error: error instanceof Error ? error.message : 'Error al preparar el pago.' }, { status: 500, headers: { 'Cache-Control': 'no-store' } });
	}
};
