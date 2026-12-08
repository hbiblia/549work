<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../../lib/supabase';
	import { categoryLabel, tr } from '../../lib/locale.svelte';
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
		if (selected.length > 5) { input.value = ''; files = []; message = tr('Puedes adjuntar hasta 5 archivos.', 'You can attach up to 5 files.'); messageError = true; return; }
		const tooLarge = selected.find((file) => file.size > 10 * 1024 * 1024);
		if (tooLarge) { input.value = ''; files = []; message = `“${tooLarge.name}” supera el límite de 10 MB.`; messageError = true; return; }
		files = selected;
		message = '';
	}
	async function signIn() {
		if (!supabase) { authError = tr('Falta configurar Supabase.', 'Supabase is not configured.'); return; }
		sessionStorage.setItem('549work-open-publish', '1');
		const { error } = await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.href } });
		if (error) { sessionStorage.removeItem('549work-open-publish'); authError = error.message; }
	}
	async function publish(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !user || submitting) return;
		if (points < cost) { message = tr(`No tienes puntos suficientes. Esta categoría cuesta ${cost} puntos y tu saldo es ${points}.`, `Not enough points. This category costs ${cost} points and your balance is ${points}.`); messageError = true; return; }
		const form = event.currentTarget as HTMLFormElement;
		const values = new FormData(form);
		submitting = true; message = ''; messageError = false;
		const uploaded: { path: string; file: File }[] = [];
		try {
			for (const file of files) {
				const path = `${user.id}/${crypto.randomUUID()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, '_').slice(-120)}`;
				const { error } = await supabase.storage.from('project-attachments').upload(path, file, { contentType: file.type, upsert: false });
				if (error) throw new Error(tr(`No se pudo subir “${file.name}”: ${error.message}`, `Could not upload “${file.name}”: ${error.message}`));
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
				if (metadataError) attachmentWarning = tr(' El pedido se publicó, pero no se pudieron asociar los adjuntos; contacta al equipo.', ' The project was posted, but its attachments could not be linked; contact support.');
			}
			message = `${tr('¡Pedido publicado!', 'Project posted!')}${attachmentWarning}`;
			messageError = false;
			window.dispatchEvent(new CustomEvent('549work:toast', { detail: { message: attachmentWarning ? tr('El proyecto se publicó, pero hubo un problema con los archivos.', 'Project posted, but there was a problem with the files.') : tr('¡Tu proyecto se publicó correctamente!', 'Your project was posted successfully!') } }));
			form.reset(); category = ''; files = [];
			const fileInput = form.querySelector<HTMLInputElement>('input[type=file]');
			if (fileInput) fileInput.value = '';
		} catch (error) {
			if (uploaded.length) await supabase.storage.from('project-attachments').remove(uploaded.map((item) => item.path));
			message = error instanceof Error ? error.message : tr('No se pudo publicar el proyecto.', 'Could not post the project.');
			messageError = true;
			const { data: balance } = await supabase.rpc('get_my_monthly_points');
			if (balance !== null) points = Number(balance);
		} finally { submitting = false; }
	}
	onMount(() => {
		if (!supabase) { loading = false; authError = tr('Falta configurar la conexión con Supabase.', 'Supabase connection is not configured.'); return; }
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

<svelte:head><title>{tr('Publicar un pedido', 'Post a project')} — 549Work</title><meta name="description" content={tr('Publica tu proyecto y encuentra profesionales en 549Work.', 'Post your project and find professionals on 549Work.')} /></svelte:head>
<div class="publish-page"><main>
	<div class="intro"><div class="eyebrow"><i></i> {tr('NUEVA OPORTUNIDAD', 'NEW OPPORTUNITY')}</div><h1>{tr('Publica tu proyecto', 'Post your project')}</h1><p>{tr('Cuéntale a la comunidad qué necesitas y define el presupuesto que ofreces en dólares estadounidenses.', 'Tell the community what you need and set your budget in US dollars.')}</p></div>
	<div class="content"><section class="form-card">
		{#if loading}<div class="auth-panel"><h2>{tr('Comprobando tu sesión…', 'Checking your session…')}</h2></div>
		{:else if !user}<div class="auth-panel"><div class="google-icon">G</div><h2>{tr('Inicia sesión para continuar', 'Sign in to continue')}</h2><p>{tr('Conecta con Google para publicar tu pedido y administrar tus puntos mensuales.', 'Connect with Google to post your project and manage your monthly points.')}</p><button class="google-button" onclick={signIn}>{tr('Continuar con Google', 'Continue with Google')} <span>→</span></button>{#if authError}<p class="error">{authError}</p>{/if}</div>
		{:else if freelancer}<div class="auth-panel"><div class="google-icon">✳</div><h2>{tr('Tu cuenta está en modo Solo freelance', 'Your account is in Freelancer-only mode')}</h2><p>{tr('En este modo no puedes publicar ni editar pedidos. Tus pedidos ya publicados siguen visibles.', 'In this mode you cannot post or edit projects. Your existing posts remain visible.')}</p><a class="button primary" href="/account">{tr('Cambiar a modo Cliente', 'Switch to Client mode')} <b>→</b></a></div>
		{:else}<form onsubmit={publish}>
			<div class="form-heading"><span class="step">01</span><div><h2>{tr('Detalles del proyecto', 'Project details')}</h2><p>{tr('Cuanto más claro sea el pedido, mejores propuestas recibirás.', 'The clearer your project brief, the better proposals you will receive.')}</p></div></div>
			<label class="field">{tr('Título del proyecto', 'Project title')} <span>*</span><input name="title" required minlength="8" maxlength="160" placeholder={tr('Ej. Diseñar una tienda online para mi marca', 'e.g. Design an online store for my brand')} /></label>
			<div class="two-fields"><label class="field">{tr('Categoría', 'Category')} <span>*</span><select name="category" required bind:value={category}><option value="">{tr('Selecciona la categoría', 'Select a category')}</option>{#each Object.keys(costs) as item}<option value={item}>{categoryLabel(item)}</option>{/each}</select></label><label class="field">{tr('Presupuesto total (USD)', 'Total budget (USD)')} <span>*</span><div class="money-input"><b>US$</b><input name="budget" type="number" min="1" max="10000000" step="0.01" required placeholder="500" /></div></label></div>
			<label class="field">{tr('Descripción', 'Description')} <span>*</span><textarea name="description" rows="7" required minlength="20" maxlength="5000" placeholder={tr('Describe qué necesitas, el objetivo del proyecto, las funciones principales y cualquier detalle que ayude a entender el alcance.', 'Describe what you need, the project goal, key features, and any details that clarify the scope.')}></textarea><small class="field-note">{tr('No incluyas contraseñas ni información sensible.', 'Do not include passwords or sensitive information.')}</small></label>
			<label class="field">{tr('Archivos de referencia', 'Reference files')} <small class="optional">({tr('opcional', 'optional')})</small><input name="attachments" type="file" multiple accept=".pdf,.png,.jpg,.jpeg,.webp,.txt,.doc,.docx,.xls,.xlsx,.ppt,.pptx,application/pdf,image/png,image/jpeg,image/webp,text/plain" onchange={handleFiles} /><small class="field-note">{tr('Hasta 5 archivos, máximo 10 MB cada uno. PDF, imágenes y documentos de Office. Serán visibles públicamente junto al pedido.', 'Up to 5 files, 10 MB each. PDFs, images, and Office documents. They will be public with the project.')}</small><span class="file-list">{files.length ? files.map((file) => `${file.name} (${(file.size / 1024 / 1024).toFixed(1)} MB)`).join(' · ') : tr('Ningún archivo seleccionado.', 'No files selected.')}</span></label>
			<div class="publish-footer"><p class="privacy-note">{tr('El pedido y sus archivos adjuntos serán públicos.', 'The project and its attachments will be public.')}</p><button class="submit-button" disabled={submitting}>{submitting ? tr('Publicando…', 'Posting…') : tr('Publicar pedido', 'Post project')} ↗</button></div>
			{#if message}<p class="message" class:error={messageError} class:success={!messageError}>{message} {#if !messageError}<a href="/">{tr('Ver proyectos', 'View projects')}</a>{/if}</p>{/if}
		</form>{/if}
	</section>
	{#if user && !freelancer}<aside class="side-column"><section class="points-card"><div class="points-title"><span>✳</span><b>{tr('Tus puntos', 'Your points')}</b></div><div class="balance">{points} <small>/ 100</small></div><p>{tr('Los puntos se renuevan al inicio de cada mes. Los puntos sin usar no se acumulan.', 'Points reset at the start of each month. Unused points do not roll over.')}</p><div class="divider"></div><div class="cost-row"><span>{tr('Coste de publicar', 'Posting cost')}</span><strong class:low-points={!!cost && points < cost}>{cost ? `${cost} ${tr('puntos', 'points')}` : tr('Selecciona categoría', 'Select a category')}</strong></div><small class="cost-note">{cost ? tr(`Se descontarán ${cost} puntos al publicar.`, `${cost} points will be deducted when you post.`) : tr('El coste depende de la categoría del proyecto.', 'The cost depends on the project category.')}</small></section><section class="tips-card"><h3>{tr('Consejos para un buen pedido', 'Tips for a great project post')}</h3><ul><li>{tr('Elige un título concreto y descriptivo.', 'Choose a clear, descriptive title.')}</li><li>{tr('Explica el objetivo y las funciones que necesitas.', 'Explain your goal and the features you need.')}</li><li>{tr('Indica un presupuesto realista en USD.', 'Set a realistic budget in USD.')}</li></ul></section></aside>{/if}
	</div>
</main></div>
<style>
	.publish-page{--green:#14a800;--ink:#203128;--muted:#6b786f;--line:#e4eae5;min-height:calc(100vh - 76px);background:#f5f8f5;color:var(--ink);font-size:14px}.publish-page main{max-width:1140px;margin:auto;padding:54px 24px 80px}.intro{margin-bottom:30px}.eyebrow{display:flex;align-items:center;gap:8px;font:11px 'DM Mono',monospace;letter-spacing:1px;color:#64736a}.eyebrow i{width:8px;height:8px;border-radius:50%;background:var(--green)}.intro h1{font-size:42px;letter-spacing:-1.7px;margin:13px 0 9px;color:#193728}.intro>p{font-size:15px;color:var(--muted);margin:0;line-height:1.65}.content{display:grid;grid-template-columns:minmax(0,1fr) 320px;gap:24px;align-items:start}.form-card,.points-card,.tips-card{background:white;border:1px solid var(--line);border-radius:16px;box-shadow:0 8px 28px #173b290a}.form-card{padding:34px 38px}.form-heading{display:flex;gap:14px;border-bottom:1px solid #edf1ed;padding-bottom:21px;margin-bottom:22px}.step{height:34px;width:34px;display:grid;place-items:center;border:1px solid #d5eacf;border-radius:50%;background:#f3faf1;color:#218619;font:12px 'DM Mono'}.form-heading h2{font-size:21px;margin:3px 0 5px}.form-heading p{font-size:13px;color:var(--muted);margin:0}.field{display:block;font-size:14px;font-weight:600;color:#3a4b40;margin:20px 0}.field>span{color:#cf4a3b}.field .optional{font-size:12px;font-weight:400;color:#89958c}.field input,.field select,.field textarea{display:block;width:100%;margin-top:9px;padding:14px 15px;border:1px solid #dce5de;border-radius:10px;background:white;color:#293a30;font:14px 'DM Sans',sans-serif}.field input,.field select{height:52px}.field input[type=file]{height:auto;padding:12px;background:#f8fbf8;font-size:13px;border-style:dashed}.field textarea{height:auto;resize:vertical;line-height:1.65;min-height:160px}.field-note{display:block;margin-top:8px;font-size:11px;color:#89958c}.file-list{display:block;margin-top:9px;font-size:12px;line-height:1.6;color:#218619;font-weight:500}.two-fields{display:grid;grid-template-columns:1fr 1fr;gap:18px}.money-input{display:flex;align-items:center;margin-top:9px;border:1px solid #dce5de;border-radius:10px;height:52px}.money-input b{padding-left:15px;font-size:13px;color:#65746a}.money-input input{width:100%;min-width:0;height:100%;margin:0;padding:0 12px;border:0}.publish-footer{display:flex;align-items:center;justify-content:space-between;gap:16px;border-top:1px solid #edf1ed;padding-top:22px;margin-top:25px}.privacy-note{max-width:360px;margin:0;font-size:12px;line-height:1.6;color:#78847b}.submit-button,.google-button{border:0;border-radius:999px;background:var(--green);color:white;padding:15px 22px;font:600 14px 'DM Sans',sans-serif;cursor:pointer;white-space:nowrap}.submit-button:disabled{opacity:.65}.message{font-size:13px;line-height:1.6}.message a{color:#16850e;font-weight:600}.error,.message.error{color:#b42318}.success{color:#16850e}.side-column{display:grid;gap:16px}.points-card,.tips-card{padding:24px}.points-title{display:flex;align-items:center;gap:10px;font-size:15px}.points-title>span{color:var(--green);font-size:21px}.balance{font-size:42px;font-weight:700;color:#1b7f13;margin-top:19px}.balance small{font-size:16px;color:#8a968e}.points-card>p{font-size:12px;line-height:1.65;color:var(--muted);margin:8px 0 17px}.divider{border-top:1px solid #edf1ed;margin:17px 0}.cost-row{display:flex;justify-content:space-between;gap:8px;font-size:12px;color:#58675d}.cost-row strong{font-size:13px;color:#16850e}.cost-row strong.low-points{color:#b42318}.cost-note{display:block;margin-top:9px;font-size:11px;color:#839087}.tips-card h3{font-size:15px;margin:0 0 13px}.tips-card ul{padding-left:19px;margin:0;color:#6c796f;font-size:12px;line-height:1.8}.auth-panel{text-align:center;padding:45px 25px}.auth-panel h2{font-size:21px}.auth-panel>p{font-size:13px;color:var(--muted);line-height:1.6}.google-icon{width:46px;height:46px;border:1px solid var(--line);border-radius:50%;display:grid;place-items:center;margin:0 auto 16px;font-size:19px;font-weight:700;color:#4285f4}.google-button{background:#fff;color:#293a30;border:1px solid #dce5de}.button.primary{display:inline-block;border-radius:99px;background:var(--green);padding:12px 18px;color:white;text-decoration:none}
	@media(max-width:760px){.publish-page main{padding:32px 14px 50px}.intro h1{font-size:32px}.content{grid-template-columns:1fr;gap:14px}.side-column{grid-row:1}.points-card{padding:17px}.balance{font-size:30px;margin:6px 0}.form-card{padding:22px 18px}.two-fields{grid-template-columns:1fr;gap:0}.publish-footer{align-items:stretch;flex-direction:column}.submit-button{width:100%}}
</style>
