import { json } from '@sveltejs/kit';
import { getAuthenticatedUser, getPayPalAccessToken, getSupabaseAdmin, paypalHeaders, paypalBase } from '../../../../lib/server/paypal';

export const POST = async ({ request }: { request: Request }) => {
	try {
		const user = await getAuthenticatedUser((request.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, ''));
		if (!user) return json({ error: 'Inicia sesión para confirmar el pago.' }, { status: 401 });
		const body = await request.json().catch(() => ({}));
		const orderId = body.orderId;
		if (typeof orderId !== 'string' || orderId.length > 64) return json({ error: 'Orden de PayPal no válida.' }, { status: 400 });
		const admin = getSupabaseAdmin();
		const { data: payment, error: paymentError } = await admin.from('project_payments').select('id,project_id,payer_id,payee_merchant_id,amount,currency,status').eq('paypal_order_id', orderId).maybeSingle();
		if (paymentError || !payment) return json({ error: 'No se encontró el pago.' }, { status: 404 });
		if (payment.payer_id !== user.id) return json({ error: 'Este pago pertenece a otra cuenta.' }, { status: 403 });
		if (payment.status === 'completed') return json({ ok: true, projectId: payment.project_id });
		if (!['created','approved'].includes(payment.status)) return json({ error: 'El pago no se puede confirmar.' }, { status: 409 });
		const accessToken = await getPayPalAccessToken();
		const response = await fetch(`${paypalBase}/v2/checkout/orders/${encodeURIComponent(orderId)}/capture`, {
			method: 'POST', headers: { ...paypalHeaders(accessToken), 'PayPal-Request-Id': crypto.randomUUID() }, body: '{}',
		});
		const result = await response.json();
		const unit = result.purchase_units?.[0];
		const capture = unit?.payments?.captures?.[0];
		if (!response.ok || result.status !== 'COMPLETED' || capture?.status !== 'COMPLETED') {
			console.error('PayPal capture did not complete', result);
			return json({ error: 'PayPal aún no confirmó el pago.' }, { status: 402 });
		}
		const capturedAmount = Number(capture.amount?.value);
		const capturedCurrency = String(capture.amount?.currency_code ?? '').toUpperCase();
		const payeeId = String(unit?.payee?.merchant_id ?? '');
		if (!Number.isFinite(capturedAmount) || Math.abs(capturedAmount - Number(payment.amount)) > 0.01 || capturedCurrency !== String(payment.currency).toUpperCase() || payeeId !== String(payment.payee_merchant_id)) {
			console.error('PayPal capture details mismatch', { orderId, capturedAmount, capturedCurrency, payeeId });
			return json({ error: 'Los detalles confirmados por PayPal no coinciden con este proyecto.' }, { status: 409 });
		}
		const { data: projectId, error: recordError } = await admin.rpc('record_paypal_capture', {
			p_order_id: orderId, p_capture_id: capture.id, p_amount: capturedAmount, p_currency: capturedCurrency,
		});
		if (recordError) {
			console.error('Unable to mark project payment complete', recordError);
			return json({ error: 'El pago se capturó, pero no se pudo actualizar el proyecto. Contacta al administrador.' }, { status: 500 });
		}
		return json({ ok: true, projectId }, { headers: { 'Cache-Control': 'no-store' } });
	} catch (error) {
		console.error('PayPal capture failed', error);
		return json({ error: error instanceof Error ? error.message : 'Error al confirmar el pago.' }, { status: 500 });
	}
};
