<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../../lib/supabase';
	import type { User } from '@supabase/supabase-js';

	const costs: Record<string, number> = { 'Desarrollo web': 10, 'Videojuegos': 30, 'Aplicaciones': 20, 'Diseño': 10, 'Programación': 15, 'Otro': 10 };
	let user = $state<User | null>(null);
	let loading = $state(true);
	let freelancer = $state(false);
	let category = $state('');
	let points = $state(0);
	let files = $state<File[]>([]);
	let message = $state('');
	let messageError = $state(false);
	let authError = $state('');
	let submitting = $state(false);
	const cost = $derived(costs[category] ?? 0);

	async function refreshAccount() {
		if (!supabase || !user) return;
		const { data, error } = await supabase.from('marketplace_profiles').select('account_type').eq('user_id', user.id).maybeSingle();
		freelancer = !!error || data?.account_type === 'freelancer';
		if (!freelancer) {
			const { data: balance, error: pointError } = await supabase.rpc('get_my_monthly_points');
			if (!pointError) points = Number(balance);
		}
	}
	function handleFiles(event: Event) {
		const input = event.currentTarget as HTMLInputElement;
		const selected = Array.from(input.files ?? []);
		if (selected.length > 5) { input.value = ''; files = []; message = 'Puedes adjuntar hasta 5 archivos.'; messageError = true; return; }
		const tooLarge = selected.find((file) => file.size > 10 * 1024 * 1024);
		if (tooLarge) { input.value = ''; files = []; message = `“${tooLarge.name}” supera el límite de 10 MB.`; messageError = true; return; }
		files = selected;
		message = '';
	}
	async function signIn() {
		if (!supabase) { authError = 'Falta configurar Supabase.'; return; }
		sessionStorage.setItem('549work-open-publish', '1');
		const { error } = await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.href } });
		if (error) { sessionStorage.removeItem('549work-open-publish'); authError = error.message; }
	}
	async function publish(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !user || submitting) return;
		if (points < cost) { message = `No tienes puntos suficientes. Esta categoría cuesta ${cost} puntos y tu saldo es ${points}.`; messageError = true; return; }
		const form = event.currentTarget as HTMLFormElement;
		const values = new FormData(form);
		submitting = true; message = ''; messageError = false;
		const uploaded: { path: string; file: File }[] = [];
		try {
			for (const file of files) {
				const path = `${user.id}/${crypto.randomUUID()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, '_').slice(-120)}`;
				const { error } = await supabase.storage.from('project-attachments').upload(path, file, { contentType: file.type, upsert: false });
				if (error) throw new Error(`No se pudo subir “${file.name}”: ${error.message}`);
				uploaded.push({ path, file });
			}
			const { data, error } = await supabase.rpc('publish_project', {
				p_title: values.get('title'), p_category: category, p_description: values.get('description'),
				p_budget: Number(values.get('budget')), p_currency: 'USD',
			});
			if (error) throw error;
			const result = Array.isArray(data) ? data[0] : data;
			points = Number(result?.points_remaining ?? points - cost);
			let attachmentWarning = '';
			if (uploaded.length) {
				const { error: metadataError } = await supabase.from('project_attachments').insert(uploaded.map(({ path, file }) => ({
					project_id: result.project_id, storage_path: path, file_name: file.name,
					content_type: file.type || 'application/octet-stream', file_size: file.size,
				})));
				if (metadataError) attachmentWarning = ' El pedido se publicó, pero no se pudieron asociar los adjuntos; contacta al equipo.';
			}
			message = `¡Pedido publicado!${attachmentWarning}`;
			messageError = false;
			window.dispatchEvent(new CustomEvent('549work:toast', { detail: { message: attachmentWarning ? 'El proyecto se publicó, pero hubo un problema con los archivos.' : '¡Tu proyecto se publicó correctamente!' } }));
			form.reset(); category = ''; files = [];
			const fileInput = form.querySelector<HTMLInputElement>('input[type=file]');
			if (fileInput) fileInput.value = '';
		} catch (error) {
			if (uploaded.length) await supabase.storage.from('project-attachments').remove(uploaded.map((item) => item.path));
			message = error instanceof Error ? error.message : 'No se pudo publicar el proyecto.';
			messageError = true;
			const { data: balance } = await supabase.rpc('get_my_monthly_points');
			if (balance !== null) points = Number(balance);
		} finally { submitting = false; }
	}
	onMount(() => {
		if (!supabase) { loading = false; authError = 'Falta configurar la conexión con Supabase.'; return; }
		let mounted = true;
		void supabase.auth.getSession().then(async ({ data }) => {
			if (!mounted) return;
			user = data.session?.user ?? null;
			loading = false;
			if (user) await refreshAccount();
			if (user && sessionStorage.getItem('549work-open-publish')) sessionStorage.removeItem('549work-open-publish');
		});
		const { data } = supabase.auth.onAuthStateChange((_event, session) => window.setTimeout(() => {
			if (!mounted) return;
			user = session?.user ?? null;
			if (user) void refreshAccount();
			else freelancer = false;
		}, 0));
		return () => { mounted = false; data.subscription.unsubscribe(); };
	});
</script>

<svelte:head><title>Publicar un pedido — 549Work</title><meta name="description" content="Publica tu proyecto y encuentra profesionales en 549Work." /></svelte:head>
<div class="publish-page"><main>
	<div class="intro"><div class="eyebrow"><i></i> NUEVA OPORTUNIDAD</div><h1>Publica tu proyecto</h1><p>Cuéntale a la comunidad qué necesitas y define el presupuesto que ofreces en dólares estadounidenses.</p></div>
	<div class="content"><section class="form-card">
		{#if loading}<div class="auth-panel"><h2>Comprobando tu sesión…</h2></div>
		{:else if !user}<div class="auth-panel"><div class="google-icon">G</div><h2>Inicia sesión para continuar</h2><p>Conecta con Google para publicar tu pedido y administrar tus puntos mensuales.</p><button class="google-button" onclick={signIn}>Continuar con Google <span>→</span></button>{#if authError}<p class="error">{authError}</p>{/if}</div>
		{:else if freelancer}<div class="auth-panel"><div class="google-icon">✳</div><h2>Tu cuenta está en modo Solo freelance</h2><p>En este modo no puedes publicar ni editar pedidos. Tus pedidos ya publicados siguen visibles.</p><a class="button primary" href="/account">Cambiar a modo Cliente <b>→</b></a></div>
		{:else}<form onsubmit={publish}>
			<div class="form-heading"><span class="step">01</span><div><h2>Detalles del proyecto</h2><p>Cuanto más claro sea el pedido, mejores propuestas recibirás.</p></div></div>
			<label class="field">Título del proyecto <span>*</span><input name="title" required minlength="8" maxlength="160" placeholder="Ej. Diseñar una tienda online para mi marca" /></label>
			<div class="two-fields"><label class="field">Categoría <span>*</span><select name="category" required bind:value={category}><option value="">Selecciona la categoría</option>{#each Object.keys(costs) as item}<option>{item}</option>{/each}</select></label><label class="field">Presupuesto total (USD) <span>*</span><div class="money-input"><b>US$</b><input name="budget" type="number" min="1" max="10000000" step="0.01" required placeholder="500" /></div></label></div>
			<label class="field">Descripción <span>*</span><textarea name="description" rows="7" required minlength="20" maxlength="5000" placeholder="Describe qué necesitas, el objetivo del proyecto, las funciones principales y cualquier detalle que ayude a entender el alcance."></textarea><small class="field-note">No incluyas contraseñas ni información sensible.</small></label>
			<label class="field">Archivos de referencia <small class="optional">(opcional)</small><input name="attachments" type="file" multiple accept=".pdf,.png,.jpg,.jpeg,.webp,.txt,.doc,.docx,.xls,.xlsx,.ppt,.pptx,application/pdf,image/png,image/jpeg,image/webp,text/plain" onchange={handleFiles} /><small class="field-note">Hasta 5 archivos, máximo 10 MB cada uno. PDF, imágenes y documentos de Office. Serán visibles públicamente junto al pedido.</small><span class="file-list">{files.length ? files.map((file) => `${file.name} (${(file.size / 1024 / 1024).toFixed(1)} MB)`).join(' · ') : 'Ningún archivo seleccionado.'}</span></label>
			<div class="publish-footer"><p class="privacy-note">El pedido y sus archivos adjuntos serán públicos.</p><button class="submit-button" disabled={submitting}>{submitting ? 'Publicando…' : 'Publicar pedido ↗'}</button></div>
			{#if message}<p class="message" class:error={messageError} class:success={!messageError}>{message} {#if !messageError}<a href="/">Ver proyectos</a>{/if}</p>{/if}
		</form>{/if}
	</section>
	{#if user && !freelancer}<aside class="side-column"><section class="points-card"><div class="points-title"><span>✳</span><b>Tus puntos</b></div><div class="balance">{points} <small>/ 100</small></div><p>Los puntos se renuevan al inicio de cada mes. Los puntos sin usar no se acumulan.</p><div class="divider"></div><div class="cost-row"><span>Coste de publicar</span><strong class:low-points={!!cost && points < cost}>{cost ? `${cost} puntos` : 'Selecciona categoría'}</strong></div><small class="cost-note">{cost ? `Se descontarán ${cost} puntos al publicar.` : 'El coste depende de la categoría del proyecto.'}</small></section><section class="tips-card"><h3>Consejos para un buen pedido</h3><ul><li>Elige un título concreto y descriptivo.</li><li>Explica el objetivo y las funciones que necesitas.</li><li>Indica un presupuesto realista en USD.</li></ul></section></aside>{/if}
	</div>
</main></div>
<style>
	.publish-page{--green:#14a800;--ink:#203128;--muted:#6b786f;--line:#e4eae5;min-height:calc(100vh - 76px);background:#f5f8f5;color:var(--ink);font-size:14px}.publish-page main{max-width:1140px;margin:auto;padding:54px 24px 80px}.intro{margin-bottom:30px}.eyebrow{display:flex;align-items:center;gap:8px;font:11px 'DM Mono',monospace;letter-spacing:1px;color:#64736a}.eyebrow i{width:8px;height:8px;border-radius:50%;background:var(--green)}.intro h1{font-size:42px;letter-spacing:-1.7px;margin:13px 0 9px;color:#193728}.intro>p{font-size:15px;color:var(--muted);margin:0;line-height:1.65}.content{display:grid;grid-template-columns:minmax(0,1fr) 320px;gap:24px;align-items:start}.form-card,.points-card,.tips-card{background:white;border:1px solid var(--line);border-radius:16px;box-shadow:0 8px 28px #173b290a}.form-card{padding:34px 38px}.form-heading{display:flex;gap:14px;border-bottom:1px solid #edf1ed;padding-bottom:21px;margin-bottom:22px}.step{height:34px;width:34px;display:grid;place-items:center;border:1px solid #d5eacf;border-radius:50%;background:#f3faf1;color:#218619;font:12px 'DM Mono'}.form-heading h2{font-size:21px;margin:3px 0 5px}.form-heading p{font-size:13px;color:var(--muted);margin:0}.field{display:block;font-size:14px;font-weight:600;color:#3a4b40;margin:20px 0}.field>span{color:#cf4a3b}.field .optional{font-size:12px;font-weight:400;color:#89958c}.field input,.field select,.field textarea{display:block;width:100%;margin-top:9px;padding:14px 15px;border:1px solid #dce5de;border-radius:10px;background:white;color:#293a30;font:14px 'DM Sans',sans-serif}.field input,.field select{height:52px}.field input[type=file]{height:auto;padding:12px;background:#f8fbf8;font-size:13px;border-style:dashed}.field textarea{height:auto;resize:vertical;line-height:1.65;min-height:160px}.field-note{display:block;margin-top:8px;font-size:11px;color:#89958c}.file-list{display:block;margin-top:9px;font-size:12px;line-height:1.6;color:#218619;font-weight:500}.two-fields{display:grid;grid-template-columns:1fr 1fr;gap:18px}.money-input{display:flex;align-items:center;margin-top:9px;border:1px solid #dce5de;border-radius:10px;height:52px}.money-input b{padding-left:15px;font-size:13px;color:#65746a}.money-input input{width:100%;min-width:0;height:100%;margin:0;padding:0 12px;border:0}.publish-footer{display:flex;align-items:center;justify-content:space-between;gap:16px;border-top:1px solid #edf1ed;padding-top:22px;margin-top:25px}.privacy-note{max-width:360px;margin:0;font-size:12px;line-height:1.6;color:#78847b}.submit-button,.google-button{border:0;border-radius:999px;background:var(--green);color:white;padding:15px 22px;font:600 14px 'DM Sans',sans-serif;cursor:pointer;white-space:nowrap}.submit-button:disabled{opacity:.65}.message{font-size:13px;line-height:1.6}.message a{color:#16850e;font-weight:600}.error,.message.error{color:#b42318}.success{color:#16850e}.side-column{display:grid;gap:16px}.points-card,.tips-card{padding:24px}.points-title{display:flex;align-items:center;gap:10px;font-size:15px}.points-title>span{color:var(--green);font-size:21px}.balance{font-size:42px;font-weight:700;color:#1b7f13;margin-top:19px}.balance small{font-size:16px;color:#8a968e}.points-card>p{font-size:12px;line-height:1.65;color:var(--muted);margin:8px 0 17px}.divider{border-top:1px solid #edf1ed;margin:17px 0}.cost-row{display:flex;justify-content:space-between;gap:8px;font-size:12px;color:#58675d}.cost-row strong{font-size:13px;color:#16850e}.cost-row strong.low-points{color:#b42318}.cost-note{display:block;margin-top:9px;font-size:11px;color:#839087}.tips-card h3{font-size:15px;margin:0 0 13px}.tips-card ul{padding-left:19px;margin:0;color:#6c796f;font-size:12px;line-height:1.8}.auth-panel{text-align:center;padding:45px 25px}.auth-panel h2{font-size:21px}.auth-panel>p{font-size:13px;color:var(--muted);line-height:1.6}.google-icon{width:46px;height:46px;border:1px solid var(--line);border-radius:50%;display:grid;place-items:center;margin:0 auto 16px;font-size:19px;font-weight:700;color:#4285f4}.google-button{background:#fff;color:#293a30;border:1px solid #dce5de}.button.primary{display:inline-block;border-radius:99px;background:var(--green);padding:12px 18px;color:white;text-decoration:none}
	@media(max-width:760px){.publish-page main{padding:32px 14px 50px}.intro h1{font-size:32px}.content{grid-template-columns:1fr;gap:14px}.side-column{grid-row:1}.points-card{padding:17px}.balance{font-size:30px;margin:6px 0}.form-card{padding:22px 18px}.two-fields{grid-template-columns:1fr;gap:0}.publish-footer{align-items:stretch;flex-direction:column}.submit-button{width:100%}}
</style>
