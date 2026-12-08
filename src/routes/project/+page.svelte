<script lang="ts">
	import { onMount } from 'svelte';
	import { page } from '$app/state';
	import { supabase } from '../../lib/supabase';
	import { categoryLabel, localeState, tr } from '../../lib/locale.svelte';
	import type { User } from '@supabase/supabase-js';
	type Attachment = { storage_path: string; file_name: string; content_type: string };
	type Project = { id: string; title: string; category: string; description: string; budget: number; currency: string; created_at: string; project_attachments: Attachment[] };
	let currentUser = $state<User | null>(null);
	let project = $state<Project | null>(null);
	let projectStatus = $state('Cargando proyecto…');
	let isLoading = $state(true);
	let projectError = $state('');
	let isAdmin = $state(false);
	let showProjectBudget = $state(false);
	let creator = $state<any>(null);
	let creatorError = $state('');
	let acceptMessage = $state('');
	let acceptError = $state(false);
	let percent = $state(50);
	let confirmOpen = $state(false);
	let attachmentsOpen = $state(false);
	let preview = $state<Attachment | null>(null);
	let busy = $state(false);
	const projectId = $derived(page.url.searchParams.get('id') ?? '');
	const money = (amount: number, currency: string) => {
		try { return new Intl.NumberFormat(localeState.current === 'en' ? 'en-US' : 'es', { style: 'currency', currency, maximumFractionDigits: 2 }).format(amount); }
		catch { return `${currency} ${amount}`; }
	};
	const published = (date: string) => {
		const hours = Math.max(0, Math.floor((Date.now() - new Date(date).getTime()) / 3600000));
		if (hours < 1) return tr('Publicado hace unos minutos', 'Posted a few minutes ago');
		if (hours < 24) return tr(`Publicado hace ${hours} h`, `Posted ${hours} hr ago`);
		const days = Math.floor(hours / 24);
		return days === 1 ? tr('Publicado ayer', 'Posted yesterday') : tr(`Publicado hace ${days} días`, `Posted ${days} days ago`);
	};
	const creatorStatus = (value: string) => ({ completed: tr('Completado', 'Completed'), cancelled: tr('Cancelado', 'Cancelled'), closed: tr('Cerrado', 'Closed'), open: tr('Publicado', 'Posted'), awaiting_payment: tr('Esperando pago', 'Awaiting payment') }[value] ?? tr('En trabajo', 'In progress'));

	async function loadCreator(user: User) {
		if (!supabase) return;
		const { data: profile } = await supabase.from('marketplace_profiles').select('account_type').eq('user_id', user.id).maybeSingle();
		if (profile?.account_type !== 'freelancer' || user.email?.trim().toLowerCase() !== 'hbiblia@gmail.com') return;
		const { data, error } = await supabase.rpc('get_project_creator', { p_project_id: projectId });
		if (error) creatorError = error.message;
		else creator = data?.[0] ?? null;
	}
	async function loadRole() {
		if (!supabase) return;
		const { data } = await supabase.auth.getSession();
		currentUser = data.session?.user ?? null;
		isAdmin = false;
		creator = null;
		const { data: setting } = await supabase.from('marketplace_settings').select('value').eq('key', 'show_project_budgets').maybeSingle();
		showProjectBudget = setting?.value === true;
		if (!currentUser) return;
		const { data: profile } = await supabase.from('marketplace_profiles').select('role').eq('user_id', currentUser.id).maybeSingle();
		isAdmin = profile?.role === 'admin' || currentUser.email?.trim().toLowerCase() === 'hbiblia@gmail.com';
		await loadCreator(currentUser);
	}
	async function signIn() {
		if (!supabase) return;
		const { error } = await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.href } });
		if (error) projectStatus = error.message;
	}
	async function acceptProject() {
		if (!supabase || !currentUser || busy) return;
		busy = true; acceptMessage = '';
		const { data, error } = await supabase.rpc('admin_take_project', { p_project_id: projectId, p_initial_payment_percent: percent });
		busy = false;
		confirmOpen = false;
		if (error) { acceptMessage = error.message; acceptError = true; return; }
		acceptMessage = tr('Trabajo aceptado. El cliente recibirá una notificación en Mis proyectos. Anticipo:', 'Work accepted. The client will receive a notification in My Projects. Deposit:') + ` ${money(Number(data?.[0]?.out_payment_amount), data?.[0]?.out_currency ?? 'USD')}.`;
		acceptError = false;
		window.setTimeout(() => window.location.assign('/'), 1800);
	}
	onMount(() => {
		let mounted = true;
		if (!projectId || !supabase) { projectStatus = projectId ? tr('No se pudo conectar con el tablón.', 'Could not connect to the marketplace.') : tr('No se indicó qué proyecto quieres ver.', 'No project was specified.'); isLoading = false; return; }
		void (async () => {
			const { data, error } = await supabase.from('projects').select('id,title,category,description,budget,currency,status,created_at,project_attachments(storage_path,file_name,content_type)').eq('id', projectId).eq('status', 'open').maybeSingle();
			if (!mounted) return;
			if (error || !data) projectError = tr('Este proyecto ya no está disponible o fue aceptado por otra persona.', 'This project is no longer available or has been accepted.');
			else project = data as Project;
			isLoading = false;
			await loadRole();
		})();
		const { data } = supabase.auth.onAuthStateChange(() => window.setTimeout(() => { if (mounted) void loadRole(); }, 0));
		const keydown = (event: KeyboardEvent) => { if (event.key === 'Escape') { preview = null; attachmentsOpen = false; confirmOpen = false; } };
		document.addEventListener('keydown', keydown);
		return () => { mounted = false; data.subscription.unsubscribe(); document.removeEventListener('keydown', keydown); };
	});
</script>

<svelte:head><title>{project ? `${project.title} — 549Work` : tr('Proyecto', 'Project') + ' — 549Work'}</title><meta name="description" content={project?.description ?? tr('Detalles de proyecto en 549Work.', 'Project details on 549Work.')} /></svelte:head>
<main class="project-page">
{#if isLoading || !project}<div class="state" aria-live="polite">{projectError || projectStatus}</div>
	{:else}<article class="project-layout"><section class="project-main"><div class="project-meta"><span class="category">{categoryLabel(project.category)}</span><span>{published(project.created_at)}</span></div><h1>{project.title}</h1><h2>{tr('Descripción del proyecto', 'Project description')}</h2><p class="description">{project.description}</p>
			{#if project.project_attachments?.length}<section class="attachments-section"><button class="attachments-toggle" onclick={() => attachmentsOpen = true}>{tr('Ver', 'View')} {project.project_attachments.length} {tr('archivo adjunto', 'attachment')}{project.project_attachments.length === 1 ? '' : tr('s', 's')} <span>↗</span></button></section>{/if}
			{#if currentUser?.email?.trim().toLowerCase() === 'hbiblia@gmail.com' && creator}<section class="creator-card"><div class="creator-heading">{#if creator.avatar_url}<img src={creator.avatar_url} alt="" />{/if}<div><div class="creator-eyebrow">{tr('INFORMACIÓN DEL CLIENTE', 'CLIENT INFORMATION')}</div><h2>{creator.display_name || tr('Cliente', 'Client')}</h2></div></div><a class="creator-email" href={creator.creator_email ? `mailto:${creator.creator_email}` : undefined}>{creator.creator_email || tr('Correo no disponible', 'Email unavailable')}</a><div class="creator-history"><h3>{tr('Historial de proyectos', 'Project history')} <span>({Number(creator.history_count) || 0})</span></h3>{#each creator.project_history ?? [] as item}<article class="creator-history-item"><div><strong>{item.title}</strong><small>{item.category}{item.created_at ? ` · ${new Date(item.created_at).toLocaleDateString(localeState.current === 'en' ? 'en-US' : 'es')}` : ''}</small></div><span>{creatorStatus(item.status)}</span></article>{/each}{#if !creator.project_history?.length}<p class="creator-empty">{tr('No hay proyectos anteriores completados o cerrados.', 'No previous projects have been completed or closed.')}</p>{/if}</div></section>{:else if creatorError}<p class="creator-message">{creatorError}</p>{/if}
		</section><aside class="project-side">{#if showProjectBudget || isAdmin}<div class="budget-card"><small>{tr('Presupuesto ofrecido', 'Budget offered')}</small><strong>{money(Number(project.budget), project.currency)}</strong><span>{tr('Precio fijo', 'Fixed price')} · {project.currency}</span></div>{/if}
			{#if isAdmin}<div class="accept-card"><h2>{tr('¿Aceptas este trabajo?', 'Would you like to accept this project?')}</h2><p>{tr('Al aceptar, el cliente recibirá una notificación y podrá pagar el anticipo para iniciar el proyecto.', 'Once accepted, the client will be notified and can pay the deposit to start the project.')}</p><label>{tr('Pago inicial', 'Initial payment')}<select bind:value={percent}><option value={50}>{tr('50% del presupuesto', '50% of budget')}</option><option value={100}>{tr('100% del presupuesto', '100% of budget')}</option></select></label><button class="accept-button" onclick={() => confirmOpen = true}>{tr('Aceptar trabajo', 'Accept project')}</button>{#if acceptMessage}<p class="accept-message" class:error={acceptError}>{acceptMessage}</p>{/if}</div>
			{:else if currentUser}<div class="admin-note">{tr('La aceptación de trabajos está disponible únicamente para el administrador.', 'Only the administrator can accept projects.')}</div>
			{:else}<div class="login-card"><h2>{tr('¿Quieres tomar este trabajo?', 'Interested in this project?')}</h2><p>{tr('Inicia sesión con la cuenta administradora para aceptar el proyecto.', 'Sign in with the administrator account to accept this project.')}</p><button class="accept-button" onclick={signIn}>{tr('Iniciar sesión', 'Sign in')}</button></div>{/if}
		</aside></article>{/if}
</main>
{#if attachmentsOpen && project}<div class="modal-overlay" role="presentation" onclick={(event) => { if (event.target === event.currentTarget) attachmentsOpen = false; }}><div class="attachments-dialog" role="dialog" aria-modal="true" aria-labelledby="attachments-title" tabindex="-1"><button class="modal-close" aria-label={tr('Cerrar','Close')} onclick={() => attachmentsOpen = false}>×</button><div class="creator-eyebrow">{tr('ARCHIVOS DEL PROYECTO','PROJECT FILES')}</div><h2 id="attachments-title">{tr('Adjuntos de referencia','Reference attachments')}</h2><p>{tr('Abre un archivo para verlo o descargarlo.','Open a file to view or download it.')}</p><div class="attachment-list">{#each project.project_attachments ?? [] as file}<div class="attachment-link"><span class="file-icon">↗</span><span class="file-name">{file.file_name}</span>{#if file.content_type?.startsWith('image/')}<button onclick={() => { preview = file; }}>{tr('Ver imagen','View image')} ↗</button>{:else}<a href={supabase?.storage.from('project-attachments').getPublicUrl(file.storage_path).data.publicUrl} target="_blank" rel="noopener noreferrer">{tr('Abrir archivo','Open file')}</a>{/if}</div>{/each}</div></div></div>{/if}
{#if preview && supabase}<div class="image-modal" role="presentation" onclick={(event) => { if (event.target === event.currentTarget) preview = null; }}><button class="image-close" onclick={() => preview = null}>×</button><img src={supabase.storage.from('project-attachments').getPublicUrl(preview.storage_path).data.publicUrl} alt={preview.file_name} /><p>{preview.file_name}</p></div>{/if}
{#if confirmOpen}<div class="confirm-overlay"><button class="confirm-backdrop" aria-label={tr('Cancelar confirmación','Cancel confirmation')} onclick={() => confirmOpen = false}></button><div class="confirm-dialog" role="alertdialog" aria-modal="true" tabindex="-1"><div class="confirm-icon">✓</div><h2>{tr('¿Aceptar este trabajo?','Accept this project?')}</h2><p>{tr('El cliente recibirá una notificación y deberá pagar el anticipo para iniciar el proyecto.','The client will be notified and must pay the deposit to start the project.')}</p><div class="confirm-actions"><button class="confirm-cancel" onclick={() => confirmOpen = false}>{tr('Volver','Back')}</button><button class="confirm-accept" disabled={busy} onclick={() => void acceptProject()}>{busy ? tr('Procesando…','Processing…') : tr('Aceptar trabajo','Accept project')}</button></div></div></div>{/if}

<style>
	.project-page{--green:#14a800;--ink:#203128;--muted:#6b786f;--line:#e4eae5;max-width:1120px;margin:auto;padding:0 24px 70px;color:var(--ink)}.state{padding:70px 10px;text-align:center;color:var(--muted);font-size:14px}.project-layout{display:grid;grid-template-columns:minmax(0,1fr) 310px;gap:28px;align-items:start;padding-top:36px}.project-main,.budget-card,.accept-card,.login-card,.admin-note{border:1px solid var(--line);border-radius:15px;background:#fff;box-shadow:0 5px 20px #173b2908}.project-main{padding:30px 34px}.project-meta{display:flex;align-items:center;gap:12px;color:#7a877e;font-size:12px}.category{border-radius:99px;background:#eff8ed;padding:7px 11px;color:#21851a;font-size:11px;font-weight:600}h1{margin:17px 0 24px;color:#193728;font-size:32px;line-height:1.25;letter-spacing:-.8px;overflow-wrap:anywhere}.project-main h2{margin:24px 0 10px;font-size:16px}.description{margin:0;color:#526157;font-size:14px;line-height:1.85;white-space:pre-wrap;overflow-wrap:anywhere}.project-side{display:grid;gap:14px}.budget-card,.accept-card,.login-card,.admin-note{padding:21px}.budget-card{display:grid;gap:7px}.budget-card small{color:var(--muted);font-size:12px}.budget-card strong{color:#16880d;font-size:27px}.budget-card span{color:#7d8980;font-size:11px}.accept-card h2,.login-card h2{margin:0 0 8px;font-size:17px}.accept-card>p,.login-card>p{color:var(--muted);font-size:12px;line-height:1.6}.accept-card label{display:grid;gap:7px;margin-bottom:13px;color:#56655b;font-size:12px}.accept-card select{height:44px;border:1px solid #dce5de;border-radius:8px;background:white;padding:0 11px}.accept-button{width:100%;border:0;border-radius:999px;background:var(--green);padding:14px 18px;color:#fff;font-size:13px;font-weight:700;cursor:pointer}.accept-button:disabled{opacity:.65}.admin-note{color:#6b796f;font-size:12px;line-height:1.6}.accept-message{font-size:11px;line-height:1.6}.error{color:#b42318}.attachments-section{margin-top:27px;padding-top:20px;border-top:1px solid #edf1ed}.attachments-toggle{display:flex;width:100%;justify-content:space-between;border:1px solid #e0e9e1;border-radius:9px;background:#f8fbf7;padding:13px 15px;color:#21851a;font-size:13px;font-weight:600;cursor:pointer}.creator-card{margin-top:28px;border:1px solid #dfe9df;border-radius:13px;background:#fbfdfb;padding:19px}.creator-heading{display:flex;align-items:center;gap:12px}.creator-heading img{width:42px;height:42px;border-radius:50%;object-fit:cover}.creator-eyebrow{color:#718076;font:9px monospace;letter-spacing:.8px}.creator-heading h2{margin:4px 0 0;font-size:16px}.creator-email{display:inline-block;margin:12px 0;color:#21851a;font-size:12px}.creator-history{border-top:1px solid #e8eee8;margin-top:5px;padding-top:12px}.creator-history h3{display:flex;justify-content:space-between;margin:0 0 9px;font-size:12px}.creator-history-item{display:flex;justify-content:space-between;gap:12px;border-top:1px solid #edf1ed;padding:10px 0}.creator-history-item>div{display:grid;gap:4px}.creator-history-item strong{font-size:11px}.creator-history-item small{color:#7a877e;font-size:10px}.creator-history-item>span{align-self:center;border-radius:99px;background:#eff8ed;padding:5px 8px;color:#397f32;font-size:9px}.creator-empty,.creator-message{color:#77847b;font-size:11px}.modal-overlay,.confirm-overlay{position:fixed;z-index:80;inset:0;display:grid;place-items:center;padding:18px;background:#12251ad9;backdrop-filter:blur(3px)}.attachments-dialog,.confirm-dialog{position:relative;width:min(100%,560px);max-height:88vh;overflow:auto;border:1px solid #e4eae5;border-radius:16px;background:white;padding:28px}.modal-close,.image-close{position:absolute;top:10px;right:14px;border:0;background:transparent;color:#748078;font-size:27px;cursor:pointer}.attachments-dialog h2{margin:10px 0 5px}.attachments-dialog>p{color:#718076;font-size:12px}.attachment-list{display:grid;gap:9px}.attachment-link{display:flex;align-items:center;gap:11px;border:1px solid #e2e9e3;border-radius:10px;padding:12px 14px}.file-icon{display:grid;width:34px;height:34px;place-items:center;border-radius:8px;background:#eef8ec;color:#21851a}.file-name{flex:1;overflow:hidden;font-size:12px;text-overflow:ellipsis;white-space:nowrap}.attachment-link a,.attachment-link button{border:0;background:none;color:#21851a;font-size:10px;text-decoration:none;cursor:pointer}.image-modal{position:fixed;z-index:100;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;background:#101712ed;padding:24px}.image-modal img{max-width:94vw;max-height:84vh;object-fit:contain}.image-modal p{color:white;font-size:12px}.image-close{top:18px;right:22px;color:white}.confirm-backdrop{position:absolute;inset:0;width:100%;height:100%;border:0;background:transparent}.confirm-dialog{width:min(100%,420px);padding:27px;box-shadow:0 25px 70px #07170e44}.confirm-icon{display:grid;width:38px;height:38px;place-items:center;border-radius:50%;background:#eff8ed;color:#21851a}.confirm-dialog h2{margin:14px 0 7px;font-size:20px}.confirm-dialog p{color:#6b796f;font-size:12px;line-height:1.7}.confirm-actions{display:flex;justify-content:flex-end;gap:9px;margin-top:22px}.confirm-cancel,.confirm-accept{border:1px solid #dfe7df;border-radius:999px;background:#fff;padding:11px 15px;cursor:pointer}.confirm-accept{border-color:#14a800;background:#14a800;color:white}.confirm-accept:disabled{opacity:.6}
	@media(max-width:760px){.project-page{padding:0 15px 40px}.project-layout{grid-template-columns:1fr;gap:14px;padding-top:20px}.project-side{grid-row:1}.project-main{padding:22px 19px}h1{font-size:26px;margin:14px 0 20px}.description{font-size:13px}}
</style>
