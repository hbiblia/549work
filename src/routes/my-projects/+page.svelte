<script lang="ts">
	import { onMount } from 'svelte';
	import { page } from '$app/state';
	import { supabase } from '../../lib/supabase';
	import { deleteProjectWithAttachments } from '../../lib/deleteProject';
	import { categoryLabel, localeState, tr } from '../../lib/locale.svelte';
	import type { User } from '@supabase/supabase-js';

	type Project = {
		id: string; owner_id: string; assigned_professional_id: string | null; title: string; category: string;
		description: string; budget: number; currency: string; status: string; initial_payment_percent: number;
		initial_payment_amount: number; payment_status: string; created_at: string;
		project_notifications: { title: string; message: string; created_at: string }[];
		project_messages: { id: string; sender_id: string; body: string; created_at: string }[];
	};
	const historyStatuses = ['completed', 'cancelled', 'closed'];
	const costs: Record<string, number> = { 'Desarrollo web':10,'Videojuegos':30,'Aplicaciones':20,'Diseño':10,'Programación':15,'Otro':10 };
	let user = $state<User | null>(null);
	let projects = $state<Project[]>([]);
	let loading = $state(true);
	let status = $state('Cargando tu cuenta…');
	let signedOut = $state(false);
	let accountType = $state('client');
	let projectChannels: any[] = [];
	let editProject = $state<Project | null>(null);
	let confirmAction = $state<null | { title: string; description: string; label: string; action: () => Promise<void>; danger?: boolean }>(null);
	let working = $state(false);
	let editMessage = $state('');
	let editBusy = $state(false);
	let editValues = $state({ title: '', category: '', budget: 0, description: '' });
	let dirty = $state(false);
	let messageBody = $state<Record<string,string>>({});
	let chatErrors = $state<Record<string,string>>({});
	const historyMode = $derived(page.url.searchParams.get('view') === 'history');
	const visibleProjects = $derived(projects.filter((project) => historyMode ? historyStatuses.includes(project.status) : !historyStatuses.includes(project.status)));
	const money = (amount:number,currency:string) => {
		try { return new Intl.NumberFormat(localeState.current === 'en' ? 'en-US' : 'es',{style:'currency',currency,maximumFractionDigits:2}).format(amount); }
		catch { return `${currency} ${amount}`; }
	};
	const dateTime = (value:string) => new Date(value).toLocaleString(localeState.current === 'en' ? 'en-US' : 'es',{dateStyle:'short',timeStyle:'short'});
	const safe = (value:string) => value.replace(/[&<>"']/g, (char) => ({ '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;' }[char] ?? char));

	function cleanupChannels() {
		const client = supabase;
		if (client) void Promise.all(projectChannels.map((channel) => client.removeChannel(channel)));
		projectChannels = [];
	}
	async function load() {
		if (!supabase) { status = tr('Falta conectar Supabase en las variables de entorno.', 'Supabase environment variables are not configured.'); loading = false; return; }
		const { data: sessionData } = await supabase.auth.getSession();
		user = sessionData.session?.user ?? null;
		if (!user) { status = tr('Inicia sesión con Google para consultar tus proyectos.', 'Sign in with Google to view your projects.'); signedOut = true; loading = false; return; }
		signedOut = false;
		const { data: profile } = await supabase.from('marketplace_profiles').select('account_type').eq('user_id', user.id).maybeSingle();
		accountType = profile?.account_type ?? 'client';
		cleanupChannels();
		const { data, error } = await supabase.from('projects')
			.select('id,owner_id,assigned_professional_id,title,category,description,budget,currency,status,initial_payment_percent,initial_payment_amount,payment_status,created_at,project_notifications(title,message,created_at),project_messages(id,sender_id,body,created_at)')
			.or(`owner_id.eq.${user.id},assigned_professional_id.eq.${user.id}`).order('created_at', { ascending: false });
		if (error) { status = error.message; loading = false; return; }
		projects = data ?? [];
		status = visibleProjects.length ? `${historyMode ? tr('En tu historial', 'In your history') : tr('Proyectos activos', 'Active projects')}: ${visibleProjects.length}.` : historyMode ? tr('Todavía no tienes proyectos en el historial.', 'You have no projects in your history yet.') : tr('No tienes proyectos activos.', 'You have no active projects.');
		loading = false;
		for (const project of projects.filter((item) => !!item.assigned_professional_id && ['awaiting_payment','in_progress'].includes(item.status))) {
			const channel = supabase.channel(`project-messages-${project.id}-${user.id}`)
				.on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'project_messages', filter: `project_id=eq.${project.id}` }, (payload) => {
					const next = payload.new as Project['project_messages'][number];
					projects = projects.map((candidate) => candidate.id === project.id && !candidate.project_messages.some((message) => message.id === next.id)
						? { ...candidate, project_messages: [...candidate.project_messages, next] } : candidate);
				}).subscribe();
			projectChannels.push(channel);
		}
	}
	function askConfirm(title: string, description: string, label: string, action: () => Promise<void>, danger = false) {
		confirmAction = { title, description, label, action, danger };
	}
	async function runConfirm() {
		if (!confirmAction) return;
		working = true;
		await confirmAction.action();
		working = false;
		confirmAction = null;
	}
	function openEdit(project: Project) {
		editProject = project;
		editValues = { title: project.title, category: project.category, budget: Number(project.budget), description: project.description };
		dirty = false; editMessage = '';
	}
	function closeEdit() {
		if (dirty) {
			askConfirm('Descartar cambios', 'Hay cambios sin guardar en este pedido. ¿Quieres salir y descartarlos?', 'Descartar cambios', async () => { editProject = null; dirty = false; });
			return;
		}
		editProject = null;
	}
	async function saveEdit(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !editProject) return;
		editBusy = true; editMessage = '';
		const { error } = await supabase.rpc('update_my_project', {
			p_project_id: editProject.id, p_title: editValues.title, p_category: editValues.category,
			p_description: editValues.description, p_budget: Number(editValues.budget),
		});
		editBusy = false;
		if (error) { editMessage = error.message; return; }
		editProject = null; dirty = false; await load();
	}
	async function sendChat(project: Project, event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !user) return;
		const body = (messageBody[project.id] ?? '').trim();
		if (!body) return;
		chatErrors[project.id] = '';
		const { error } = await supabase.from('project_messages').insert({ project_id: project.id, sender_id: user.id, body });
		if (error) { chatErrors[project.id] = error.message; return; }
		messageBody[project.id] = '';
	}
	async function pay(project: Project) {
		if (!supabase || !user) return;
		try {
			const { data } = await supabase.auth.getSession();
			const response = await fetch('/api/paypal/create-order', { method:'POST', headers:{'Content-Type':'application/json','Authorization':`Bearer ${data.session?.access_token ?? ''}`}, body:JSON.stringify({ projectId:project.id }) });
			const result = await response.json();
			if (!response.ok) throw new Error(result.error ?? 'No se pudo iniciar el pago.');
			window.location.assign(result.approvalUrl);
		} catch (error) { status = error instanceof Error ? error.message : 'Error al conectar con PayPal.'; }
	}
	async function signIn() {
		if (!supabase) return;
		const { error } = await supabase.auth.signInWithOAuth({ provider:'google', options:{ redirectTo:window.location.href } });
		if (error) status = error.message;
	}
	onMount(() => {
		let mounted = true;
		void load();
		const { data } = supabase?.auth.onAuthStateChange((_event, session) => window.setTimeout(() => {
			if (!mounted) return;
			if (session?.user) void load();
			else { user = null; signedOut = true; projects = []; status = tr('Inicia sesión con Google para consultar tus proyectos.', 'Sign in with Google to view your projects.'); }
		}, 0)) ?? { data: { subscription: { unsubscribe() {} } } };
		const keydown = (event: KeyboardEvent) => { if (event.key === 'Escape') { if (confirmAction) confirmAction = null; else if (editProject) closeEdit(); } };
		document.addEventListener('keydown', keydown);
		return () => { mounted = false; data.subscription.unsubscribe(); cleanupChannels(); document.removeEventListener('keydown', keydown); };
	});
</script>

<svelte:head><title>{historyMode ? tr('Historial', 'History') : tr('Mis proyectos', 'My projects')} — 549Work</title></svelte:head>
<main class="page"><section class="heading"><div class="eyebrow">{tr('PANEL DEL CLIENTE', 'CLIENT DASHBOARD')}</div><h1>{historyMode ? tr('Historial de proyectos', 'Project history') : tr('Mis proyectos', 'My projects')}</h1><p>{tr('Revisa el estado de tus pedidos y confirma el pago inicial para comenzar el trabajo.', 'Track your projects and confirm the initial payment to get work started.')}</p></section>
	<div class="notice" aria-live="polite">{status}</div>
	{#if user && accountType === 'freelancer'}<div class="mode-notice">{tr('Estás en modo', 'You are in')} <strong>{tr('Solo freelance','Freelancer-only')}</strong>. {tr('Tus pedidos publicados siguen activos, pero no puedes editarlos.', 'Your existing posts remain active, but you cannot edit them.')} <a href="/account">{tr('Cambiar a modo Cliente','Switch to Client mode')}</a></div>{/if}
	{#if user}<nav class="project-tabs"><a class:selected={!historyMode} href="/my-projects">{tr('Proyectos activos', 'Active projects')}</a><a class:selected={historyMode} href="/my-projects?view=history">{tr('Historial', 'History')}</a></nav>{/if}
	{#if !loading && user}<div class="list">{#each visibleProjects as project (project.id)}
		{@const awaiting = project.status === 'awaiting_payment' && project.payment_status === 'pending'}
		{@const stages = [tr('Publicado','Posted'),tr('Aceptado','Accepted'),tr('En trabajo','In progress'),tr('Completado','Completed')]}
		{@const stateIndex = project.status === 'completed' ? 3 : project.status === 'in_progress' ? 2 : awaiting ? 1 : 0}
		{@const cancelled = ['cancelled','closed'].includes(project.status)}
		{@const state = project.status === 'cancelled' ? tr('Cancelado','Cancelled') : project.status === 'closed' ? tr('Cerrado','Closed') : awaiting ? tr('Aceptado · esperando pago','Accepted · awaiting payment') : stages[stateIndex]}
		<article class="project" id={project.id}><div class="top"><span>{categoryLabel(project.category)}{project.owner_id === user?.id ? ` · ${tr('Cliente','Client')}` : ` · ${tr('Profesional asignado','Assigned professional')}`}</span><b class:pending={awaiting}>{state}</b></div><h2>{project.title}</h2><p>{tr('Presupuesto total:', 'Total budget:')} <strong>{money(Number(project.budget), project.currency)}</strong></p>
			<section class="progress" class:cancelled aria-label={`${tr('Estado','Status')}: ${state}`}><div class="progress-track"><span style={`width:${cancelled ? 0 : stateIndex / 3 * 100}%`}></span></div><div class="progress-steps">{#each stages as stage, index}<div class="progress-step" class:reached={!cancelled && index <= stateIndex} class:current={!cancelled && index === stateIndex}><i>{!cancelled && index < stateIndex ? '✓' : index + 1}</i><small>{stage}</small></div>{/each}</div>{#if cancelled}<p class="cancelled-label">{state}</p>{:else if awaiting}<p class="progress-note">{tr('El proyecto comenzará cuando se confirme el anticipo.', 'Work begins once the deposit is confirmed.')}</p>{/if}</section>
			{#each project.project_notifications ?? [] as notice}<div class="project-notification"><span>✓</span><div><strong>{notice.title}</strong><p>{notice.message}</p></div></div>{/each}
			{#if awaiting && project.owner_id === user?.id}<div class="payment"><div><small>{tr('Pago inicial requerido', 'Initial payment required')} ({project.initial_payment_percent}%)</small><strong>{money(Number(project.initial_payment_amount),project.currency)}</strong><span>{tr('Se enviará al PayPal del profesional asignado.', 'It will be sent to the assigned professional’s PayPal.')}</span></div><button class="pay-button" onclick={() => askConfirm(tr('Confirmar anticipo', 'Confirm deposit'), tr(`Vas a continuar a PayPal para pagar ${money(Number(project.initial_payment_amount),project.currency)} como anticipo de “${project.title}”. ¿Deseas continuar?`, `You will continue to PayPal to pay ${money(Number(project.initial_payment_amount),project.currency)} as a deposit for “${project.title}”. Continue?`), tr('Continuar a PayPal', 'Continue to PayPal'), async () => pay(project))}>{tr('Pagar con PayPal', 'Pay with PayPal')} ↗</button></div>{/if}
			{#if project.status === 'open' && accountType === 'client'}<div class="project-actions"><button class="edit-project-button" onclick={() => openEdit(project)}>{tr('Editar pedido','Edit project')}</button><button class="delete-project-button" onclick={() => askConfirm(tr('Eliminar pedido','Delete project'), tr(`¿Seguro que quieres eliminar “${project.title}”? Se borrarán también sus archivos adjuntos. Esta acción no se puede deshacer.`, `Are you sure you want to delete “${project.title}”? Its attachments will also be deleted. This cannot be undone.`), tr('Eliminar pedido','Delete project'), async () => { try { await deleteProjectWithAttachments(project.id); await load(); } catch (error) { status = error instanceof Error ? error.message : String(error); } }, true)}>{tr('Eliminar pedido','Delete project')}</button></div>{/if}
			{#if project.assigned_professional_id && !cancelled}<section class="conversation"><div class="conversation-heading"><div><h3>{tr('Conversación del proyecto','Project conversation')}</h3><p>{tr('Chat privado entre el cliente y 549Work','Private chat between the client and 549Work')}</p></div><span>● {tr('Privada','Private')}</span></div><div class="chat-messages">{#each [...(project.project_messages ?? [])].sort((a,b) => new Date(a.created_at).getTime()-new Date(b.created_at).getTime()) as message (message.id)}<article class="chat-message" class:mine={message.sender_id === user?.id}><div class="chat-message-meta"><strong>{message.sender_id === user?.id ? tr('Tú','You') : message.sender_id === project.owner_id ? tr('Cliente','Client') : '549Work'}</strong><time>{dateTime(message.created_at)}</time></div><p>{message.body}</p></article>{/each}{#if !project.project_messages?.length}<p class="chat-empty">{tr('Aún no hay mensajes. Puedes iniciar la conversación aquí.', 'No messages yet. You can start the conversation here.')}</p>{/if}</div>
				{#if ['awaiting_payment','in_progress'].includes(project.status)}<form class="chat-form" onsubmit={(event) => void sendChat(project,event)}><textarea bind:value={messageBody[project.id]} rows="2" maxlength="3000" required placeholder={tr('Escribe un mensaje para el cliente…', 'Write a message to the client…')}></textarea><button type="submit">{tr('Enviar','Send')} ↗</button>{#if chatErrors[project.id]}<p class="chat-error">{chatErrors[project.id]}</p>{/if}</form>{:else}<p class="chat-closed">{tr('El proyecto está completado. La conversación quedó archivada.', 'This project is complete. The conversation has been archived.')}</p>{/if}
			</section>{/if}
		</article>
	{/each}</div>{/if}
	{#if signedOut}<button class="sign-in" onclick={signIn}>{tr('Continuar con Google','Continue with Google')}</button>{/if}
</main>

{#if editProject}<div class="overlay" role="presentation" onclick={(event) => { if (event.target === event.currentTarget) closeEdit(); }}><section class="dialog"><button class="close" aria-label={tr('Cerrar','Close')} onclick={closeEdit}>×</button><div class="eyebrow">{tr('EDITAR PEDIDO','EDIT PROJECT')}</div><h2>{tr('Actualiza tu proyecto','Update your project')}</h2><p class="edit-intro">{tr('Puedes modificarlo mientras siga publicado y nadie lo haya aceptado.', 'You can edit it while it is still open and has not been accepted.')}</p><form onsubmit={saveEdit} oninput={() => dirty = true}><label>{tr('Título del proyecto','Project title')}<input bind:value={editValues.title} required minlength="8" maxlength="160" /></label><label>{tr('Categoría','Category')}<select bind:value={editValues.category} required>{#each Object.keys(costs) as category}<option value={category}>{categoryLabel(category)}</option>{/each}</select></label><label>{tr('Presupuesto (USD)','Budget (USD)')}<input bind:value={editValues.budget} type="number" min="1" max="10000000" step="0.01" required /></label><label>{tr('Descripción','Description')}<textarea bind:value={editValues.description} rows="7" required minlength="20" maxlength="5000"></textarea></label><p class="edit-hint">{tr('Si cambias la categoría, los puntos se ajustarán según la diferencia entre ambas categorías.', 'If you change the category, points will be adjusted based on the difference.')}</p><div class="edit-actions"><button type="button" class="confirm-cancel" onclick={closeEdit}>{tr('Cancelar','Cancel')}</button><button type="submit" class="confirm-accept" disabled={editBusy}>{editBusy ? tr('Guardando…','Saving…') : tr('Guardar cambios','Save changes')}</button></div>{#if editMessage}<p class="chat-error">{editMessage}</p>{/if}</form></section></div>{/if}
{#if confirmAction}<div class="overlay confirm-overlay"><button class="confirm-backdrop" aria-label={tr('Cerrar confirmación','Close confirmation')} onclick={() => confirmAction = null}></button><section class="confirm-dialog" role="alertdialog" aria-modal="true"><div class="confirm-icon">!</div><h2>{confirmAction.title}</h2><p>{confirmAction.description}</p><div class="confirm-actions"><button class="confirm-cancel" onclick={() => confirmAction = null}>{tr('Cancelar','Cancel')}</button><button class="confirm-accept" class:danger={confirmAction.danger} disabled={working} onclick={() => void runConfirm()}>{working ? tr('Procesando…','Processing…') : confirmAction.label}</button></div></section></div>{/if}

<style>
	.page{max-width:860px;margin:auto;padding:28px 22px 70px;color:#22352a}.heading{padding:30px 0 20px}.eyebrow{font:10px monospace;letter-spacing:1px;color:#64746a}.heading h1{font-size:34px;letter-spacing:-1.5px;margin:9px 0}.heading p,.notice{font-size:12px;line-height:1.6;color:#708076}.notice{margin:10px 0}.list{display:grid;gap:15px;margin-top:18px}.project{padding:22px 24px;border:0;border-radius:14px;background:#fff;box-shadow:none}.top{display:flex;align-items:center;justify-content:space-between;gap:12px;color:#398832;font-size:11px}.top b{border-radius:99px;background:#eff8ed;padding:7px 10px;color:#287c20;font-size:10px;font-weight:600;text-align:right}.top b.pending{background:#fff7e6;color:#9b6810}.project h2{margin:14px 0 8px;font-size:20px;line-height:1.35;overflow-wrap:anywhere}.project>p{color:#67766c;font-size:13px}.progress{margin:21px 0 15px;padding:17px 16px 12px;border:1px solid #e8eee8;border-radius:11px;background:#fbfdfb}.progress-track{height:5px;margin:7px 7% -2px;border-radius:99px;background:#e7eee7;overflow:hidden}.progress-track span{display:block;height:100%;border-radius:inherit;background:linear-gradient(90deg,#73c769,#14a800)}.progress-steps{display:grid;grid-template-columns:repeat(4,1fr)}.progress-step{display:grid;justify-items:center;gap:7px;color:#98a39b;text-align:center}.progress-step i{display:grid;place-items:center;width:25px;height:25px;border:2px solid #dce5dd;border-radius:50%;background:#fff;font-size:10px;font-style:normal;font-weight:700}.progress-step small{font-size:9px;white-space:nowrap}.progress-step.reached{color:#21851a}.progress-step.reached i{border-color:#74c86a;background:#f1faef;color:#18840f}.progress-step.current i{box-shadow:0 0 0 4px #14a8001c}.progress-note,.cancelled-label{margin:13px 0 0;color:#9b6810;font-size:10px;text-align:center}.cancelled-label{color:#a4473b}.cancelled .progress-step{opacity:.5}.project-notification{display:flex;gap:10px;align-items:flex-start;margin-top:14px;border:1px solid #d9ecd5;border-radius:9px;background:#f4faf2;padding:12px}.project-notification>span{display:grid;width:22px;height:22px;place-items:center;border-radius:50%;background:#ddf1d8;color:#16850d}.project-notification strong{font-size:11px;color:#216b1b}.project-notification p{margin:4px 0 0;color:#526157;font-size:10px;line-height:1.5}.payment{display:flex;align-items:center;justify-content:space-between;gap:16px;margin-top:17px;border-top:1px solid #ebf0eb;padding-top:16px}.payment>div{display:grid;gap:5px}.payment small,.payment span{color:#6b796f;font-size:11px}.payment strong{color:#16880d;font-size:22px}.pay-button,.sign-in{border:0;border-radius:999px;background:#14a800;padding:12px 17px;color:white;font-size:12px;font-weight:600;cursor:pointer}.project-actions{display:flex;flex-wrap:wrap;gap:9px;margin-top:15px}.edit-project-button,.delete-project-button{border:1px solid #b8dcb2;border-radius:9px;background:#f5fbf3;padding:10px 14px;color:#21851a;font-size:12px;font-weight:600;cursor:pointer}.delete-project-button{border-color:#f0d6d3;background:#fff8f7;color:#a33d35}.conversation{margin-top:19px;border:1px solid #e2eae2;border-radius:12px;background:#fbfdfb;overflow:hidden}.conversation-heading{display:flex;align-items:center;justify-content:space-between;border-bottom:1px solid #e8eee8;background:#fff;padding:14px 16px}.conversation-heading h3{margin:0;font-size:13px}.conversation-heading p{margin:4px 0 0;color:#78847b;font-size:10px}.conversation-heading>span{border-radius:99px;background:#eff8ed;padding:6px 9px;color:#21851a;font-size:9px}.chat-messages{display:flex;max-height:300px;min-height:90px;flex-direction:column;gap:10px;overflow:auto;padding:14px}.chat-message{max-width:82%;align-self:flex-start;border:1px solid #e5ebe5;border-radius:11px 11px 11px 3px;background:white;padding:9px 11px}.chat-message.mine{align-self:flex-end;border-color:#d9ecd5;border-radius:11px 11px 3px 11px;background:#f0f8ee}.chat-message-meta{display:flex;gap:10px}.chat-message-meta strong{color:#337d2a;font-size:10px}.chat-message-meta time{color:#99a39b;font-size:9px}.chat-message p{margin:5px 0 0;color:#34443a;font-size:12px;line-height:1.55;white-space:pre-wrap;overflow-wrap:anywhere}.chat-empty{margin:auto;color:#89958c;font-size:11px;text-align:center}.chat-form{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:8px;border-top:1px solid #e8eee8;background:#fff;padding:12px}.chat-form textarea{min-height:42px;resize:vertical;border:1px solid #dce5de;border-radius:9px;padding:10px 11px;font:12px 'DM Sans',sans-serif}.chat-form button{align-self:end;border:0;border-radius:9px;background:#14a800;padding:11px 14px;color:white;font-size:11px;cursor:pointer}.chat-error{grid-column:1/-1;margin:0;color:#b42318;font-size:11px}.chat-closed{margin:0;border-top:1px solid #e8eee8;padding:11px 14px;color:#7b877e;font-size:10px}.project-tabs{display:flex;gap:8px;margin:17px 0 4px;border-bottom:1px solid #e7ece7}.project-tabs a{position:relative;padding:10px 13px;color:#718076;font-size:12px;font-weight:600;text-decoration:none}.project-tabs a.selected{color:#16850e}.project-tabs a.selected:after{position:absolute;right:10px;bottom:-1px;left:10px;height:2px;background:#14a800;content:""}.mode-notice{margin:10px 0;border:1px solid #dcebd8;border-radius:9px;background:#f4faf2;padding:12px 14px;color:#526157;font-size:11px}.mode-notice a{color:#16850e;font-weight:700}.overlay{position:fixed;z-index:60;inset:18px;display:grid;place-items:center;padding:18px;background:#12251ad9;backdrop-filter:blur(3px)}.dialog,.confirm-dialog{position:relative;width:min(100%,650px);max-height:92vh;overflow:auto;border-radius:16px;background:white;padding:30px;box-shadow:0 25px 70px #07170e44}.close{position:absolute;top:12px;right:14px;border:0;background:none;color:#748078;font-size:28px;cursor:pointer}.dialog h2{margin:10px 30px 6px 0;font-size:25px}.edit-intro,.edit-hint{color:#718076;font-size:12px;line-height:1.6}.dialog label{display:grid;gap:7px;margin:14px 0;font-size:12px;font-weight:600}.dialog input,.dialog select,.dialog textarea{width:100%;border:1px solid #dce5de;border-radius:9px;background:white;padding:12px 13px;font:13px 'DM Sans',sans-serif}.edit-hint{border-radius:8px;background:#f6faf5;padding:10px 12px;font-size:10px}.edit-actions,.confirm-actions{display:flex;justify-content:flex-end;gap:10px;margin-top:18px}.confirm-cancel,.confirm-accept{border:1px solid #dfe7df;border-radius:999px;background:#fff;padding:11px 16px;color:#59685e;font-size:12px;cursor:pointer}.confirm-accept{border-color:#14a800;background:#14a800;color:white}.confirm-accept.danger{border-color:#b42318;background:#b42318}.confirm-dialog{width:min(100%,420px);padding:27px}.confirm-icon{display:grid;width:38px;height:38px;place-items:center;border-radius:50%;background:#fff2e9;color:#bd5c20}.confirm-dialog h2{margin:14px 0 7px;font-size:20px}.confirm-dialog p{font-size:12px;line-height:1.7;color:#6b796f}.confirm-backdrop{position:absolute;inset:0;width:100%;height:100%;border:0;background:transparent}.confirm-overlay{z-index:70}
	@media(max-width:560px){.page{padding:18px 14px}.heading h1{font-size:29px}.payment{align-items:stretch;flex-direction:column}.pay-button{width:100%}.progress{padding:15px 10px 11px}.progress-step small{font-size:8px}.project{padding:18px 16px}.chat-message{max-width:94%}.chat-form{grid-template-columns:1fr}.chat-form button{justify-self:end}.overlay{inset:14px;padding:12px}.dialog{padding:25px 18px}}
</style>
