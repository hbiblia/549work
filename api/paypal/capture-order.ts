import {
	getAuthenticatedUser, getBearer, getPayPalAccessToken, getSupabaseAdmin,
	json, paypalHeaders, paypalBase, requestBody,
} from '../../lib/server/paypal';

export default async function handler(req: any, res: any) {
	if (req.method !== 'POST') return json(res, 405, { error: 'Método no permitido.' });
	try {
		const user = await getAuthenticatedUser(getBearer(req));
		if (!user) return json(res, 401, { error: 'Inicia sesión para confirmar el pago.' });
		const orderId = requestBody(req).orderId;
		if (typeof orderId !== 'string' || orderId.length > 64) return json(res, 400, { error: 'Orden de PayPal no válida.' });

		const admin = getSupabaseAdmin();
		const { data: payment, error: paymentError } = await admin.from('project_payments')
			.select('id,project_id,payer_id,payee_merchant_id,amount,currency,status')
			.eq('paypal_order_id', orderId).maybeSingle();
		if (paymentError || !payment) return json(res, 404, { error: 'No se encontró el pago.' });
		if (payment.payer_id !== user.id) return json(res, 403, { error: 'Este pago pertenece a otra cuenta.' });
		if (payment.status === 'completed') return json(res, 200, { ok: true, projectId: payment.project_id });
		if (!['created', 'approved'].includes(payment.status)) return json(res, 409, { error: 'El pago no se puede confirmar.' });

		const accessToken = await getPayPalAccessToken();
		const response = await fetch(`${paypalBase}/v2/checkout/orders/${encodeURIComponent(orderId)}/capture`, {
			method: 'POST',
			headers: { ...paypalHeaders(accessToken), 'PayPal-Request-Id': crypto.randomUUID() },
			body: '{}',
		});
		const result = await response.json();
		const unit = result.purchase_units?.[0];
		const capture = unit?.payments?.captures?.[0];
		if (!response.ok || result.status !== 'COMPLETED' || capture?.status !== 'COMPLETED') {
			console.error('PayPal capture did not complete', result);
			return json(res, 402, { error: 'PayPal aún no confirmó el pago.' });
		}
		const capturedAmount = Number(capture.amount?.value);
		const capturedCurrency = String(capture.amount?.currency_code ?? '').toUpperCase();
		const payeeId = String(unit?.payee?.merchant_id ?? '');
		if (!Number.isFinite(capturedAmount)
			|| Math.abs(capturedAmount - Number(payment.amount)) > 0.01
			|| capturedCurrency !== String(payment.currency).toUpperCase()
			|| payeeId !== String(payment.payee_merchant_id)) {
			console.error('PayPal capture details mismatch', { orderId, capturedAmount, capturedCurrency, payeeId });
			return json(res, 409, { error: 'Los detalles confirmados por PayPal no coinciden con este proyecto.' });
		}

		const { data: projectId, error: recordError } = await admin.rpc('record_paypal_capture', {
			p_order_id: orderId,
			p_capture_id: capture.id,
			p_amount: capturedAmount,
			p_currency: capturedCurrency,
		});
		if (recordError) {
			console.error('Unable to mark project payment complete', recordError);
			return json(res, 500, { error: 'El pago se capturó, pero no se pudo actualizar el proyecto. Contacta al administrador.' });
		}
		return json(res, 200, { ok: true, projectId });
	} catch (error) {
		console.error('PayPal capture failed', error);
		return json(res, 500, { error: error instanceof Error ? error.message : 'Error al confirmar el pago.' });
	}
}
