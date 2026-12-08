<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../../lib/supabase';
	import { deleteProjectWithAttachments } from '../../lib/deleteProject';
	import { categoryLabel, localeState, tr } from '../../lib/locale.svelte';
	import type { User } from '@supabase/supabase-js';

	type Project = { id: string; owner_id: string; title: string; category: string; description: string; budget: number; currency: string; status: string; created_at: string };
	const historyStatuses = ['completed', 'cancelled', 'closed'];
	const projectStages = $derived([tr('Publicado', 'Posted'), tr('Aceptado', 'Accepted'), tr('En trabajo', 'In progress'), tr('Completado', 'Completed')]);
	const categories = ['Desarrollo web', 'Videojuegos', 'Aplicaciones', 'Diseño', 'Programación', 'Otro'];
	const countries = ['Argentina','Australia','Bolivia','Brasil','Canadá','Chile','Colombia','Costa Rica','Cuba','Ecuador','El Salvador','España','Estados Unidos','Guatemala','Honduras','México','Nicaragua','Panamá','Paraguay','Perú','Puerto Rico','República Dominicana','Uruguay','Venezuela','Otro'];
	let user = $state<User | null>(null);
	let loading = $state(true);
	let loginError = $state('');
	let profileMessage = $state('');
	let modeMessage = $state('');
	let view = $state('profile');
	let projects = $state<Project[]>([]);
	let profile = $state({ full_name: '', phone: '', country: '', bio: '' });
	let accountType = $state('client');
	let freelanceAllowed = $derived(user?.email?.trim().toLowerCase() === 'hbiblia@gmail.com');
	let projectError = $state('');
	let savingProfile = $state(false);
	let savingMode = $state(false);
	let showProjectBudgets = $state(false);
	let savingBudgetVisibility = $state(false);
	let budgetVisibilityMessage = $state('');
	let paypalOnboarded = $state(false);
	let paypalBusy = $state(false);
	let paypalMessage = $state('');
	let paypalMessageError = $state(false);
	let paypalConsent = $state(false);
	let projectActionMessage = $state('');
	let projectBusy = $state(false);
	let pendingDeleteProject = $state<Project | null>(null);
	let detailProject = $state<Project | null>(null);
	let editProject = $state<Project | null>(null);
	let editValues = $state({ title: '', category: '', description: '', budget: 0 });
	let editMessage = $state('');
	let editBusy = $state(false);
	const isHistory = $derived(view === 'history');
	const currentProjects = $derived(projects.filter((project) => isHistory ? historyStatuses.includes(project.status) : !historyStatuses.includes(project.status)));
	const statusLabel = (status: string) => ({ completed: tr('Completado', 'Completed'), cancelled: tr('Cancelado', 'Cancelled'), closed: tr('Cerrado', 'Closed'), awaiting_payment: tr('Esperando pago', 'Awaiting payment'), in_progress: tr('En trabajo', 'In progress'), open: tr('Publicado', 'Posted') }[status] ?? tr('Publicado', 'Posted'));
	const money = (amount: number, currency: string) => {
		try { return new Intl.NumberFormat(localeState.current === 'en' ? 'en-US' : 'es', { style: 'currency', currency: currency || 'USD', maximumFractionDigits: 2 }).format(amount || 0); }
		catch { return `${currency || 'USD'} ${amount || 0}`; }
	};

	async function loadAccount(current: User) {
		if (!supabase) return;
		const [profileResult, projectResult, settingResult] = await Promise.all([
			supabase.from('marketplace_profiles').select('account_type,display_name,phone,country,bio,paypal_onboarded').eq('user_id', current.id).maybeSingle(),
			supabase.from('projects').select('id,owner_id,title,category,description,budget,currency,status,created_at').or(`owner_id.eq.${current.id},assigned_professional_id.eq.${current.id}`).order('created_at', { ascending: false }),
			freelanceAllowed
				? supabase.from('marketplace_settings').select('value').eq('key', 'show_project_budgets').maybeSingle()
				: Promise.resolve({ data: null, error: null }),
		]);
		showProjectBudgets = settingResult.data?.value === true;
		paypalOnboarded = profileResult.data?.paypal_onboarded === true;
		profileMessage = profileResult.error?.message ?? '';
		if (profileResult.data) {
			profile = {
				full_name: profileResult.data.display_name ?? current.user_metadata?.full_name ?? current.user_metadata?.name ?? '',
				phone: profileResult.data.phone ?? '',
				country: profileResult.data.country ?? '',
				bio: profileResult.data.bio ?? '',
			};
			accountType = profileResult.data.account_type === 'freelancer' && freelanceAllowed ? 'freelancer' : 'client';
		} else {
			profile.full_name = current.user_metadata?.full_name ?? current.user_metadata?.name ?? '';
		}
		projectError = projectResult.error?.message ?? '';
		projects = projectResult.data ?? [];
	}

	async function signIn() {
		if (!supabase) { loginError = 'Falta configurar Supabase.'; return; }
		const { error } = await supabase.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: window.location.href } });
		if (error) loginError = error.message;
	}
	async function saveProfile(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !user) return;
		savingProfile = true; profileMessage = '';
		const { error } = await supabase.rpc('update_my_profile', {
			p_display_name: profile.full_name.trim(),
			p_phone: profile.phone.trim() || null,
			p_country: profile.country || null,
			p_bio: profile.bio.trim() || null,
		});
		savingProfile = false;
		profileMessage = error?.message ?? 'Perfil actualizado correctamente.';
	}
	async function saveMode(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !user) return;
		if (accountType === 'freelancer' && !freelanceAllowed) { modeMessage = 'El modo freelance está reservado para la cuenta autorizada.'; return; }
		savingMode = true; modeMessage = '';
		const { error } = await supabase.rpc('set_my_account_type', { p_account_type: accountType });
		savingMode = false;
		modeMessage = error?.message ?? (accountType === 'freelancer' ? 'Modo Solo freelance guardado. Tus pedidos existentes permanecen visibles.' : 'Modo Cliente guardado. Ya puedes publicar y editar pedidos.');
	}
	async function toggleProjectBudgetVisibility() {
		if (!supabase || !freelanceAllowed) return;
		savingBudgetVisibility = true;
		budgetVisibilityMessage = '';
		const nextValue = !showProjectBudgets;
		const { error } = await supabase.from('marketplace_settings').upsert({
			key: 'show_project_budgets',
			value: nextValue,
			updated_at: new Date().toISOString(),
		});
		savingBudgetVisibility = false;
		if (error) {
			budgetVisibilityMessage = `No se pudo guardar: ${error.message}`;
			return;
		}
		showProjectBudgets = nextValue;
		budgetVisibilityMessage = nextValue
			? 'Los presupuestos ahora son visibles para todos.'
			: 'Los presupuestos solo serán visibles para ti como administrador.';
	}
	async function connectPayPal() {
		if (!supabase || !user || paypalBusy) return;
		paypalBusy = true;
		paypalMessage = '';
		paypalMessageError = false;
		try {
			const { data } = await supabase.auth.getSession();
			const token = data.session?.access_token;
			if (!token) throw new Error(tr('Tu sesión expiró. Inicia sesión de nuevo.', 'Your session expired. Please sign in again.'));
			const response = await fetch('/api/paypal/onboarding/start', {
				method: 'POST',
				headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
				body: JSON.stringify({ shareDataConsent: paypalConsent }),
			});
			const result = await response.json();
			if (!response.ok) throw new Error(result.error || tr('No se pudo conectar con PayPal.', 'Could not connect to PayPal.'));
			const approvalUrl = new URL(result.approvalUrl);
			if (approvalUrl.protocol !== 'https:' || !/(^|\.)paypal\.com$/i.test(approvalUrl.hostname)) {
				throw new Error(tr('PayPal devolvió un enlace no válido.', 'PayPal returned an invalid link.'));
			}
			window.location.assign(approvalUrl.href);
		} catch (error) {
			paypalMessage = error instanceof Error ? error.message : String(error);
			paypalMessageError = true;
		} finally {
			paypalBusy = false;
		}
	}
	async function finishPayPalReturn(current: User) {
		if (!supabase) return;
		const params = new URLSearchParams(window.location.search);
		if (params.get('paypal') !== 'return') return;
		paypalBusy = true;
		paypalMessage = '';
		try {
			const { data } = await supabase.auth.getSession();
			const token = data.session?.access_token;
			if (!token) throw new Error(tr('Inicia sesión de nuevo para verificar PayPal.', 'Sign in again to verify PayPal.'));
			const response = await fetch('/api/paypal/onboarding/complete', {
				method: 'POST',
				headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
				body: JSON.stringify({
					merchantId: params.get('merchantId'),
					merchantIdInPayPal: params.get('merchantIdInPayPal'),
					permissionsGranted: params.get('permissionsGranted'),
					consentStatus: params.get('consentStatus'),
				}),
			});
			const result = await response.json();
			if (!response.ok) throw new Error(result.error || tr('PayPal aún no ha completado la conexión.', 'PayPal has not completed the connection yet.'));
			paypalOnboarded = result.connected === true;
			paypalMessage = paypalOnboarded
				? tr('PayPal está conectado y listo para recibir pagos.', 'PayPal is connected and ready to receive payments.')
				: tr('PayPal todavía no está listo para recibir pagos.', 'PayPal is not ready to receive payments yet.');
			paypalMessageError = !paypalOnboarded;
			await loadAccount(current);
		} catch (error) {
			paypalMessage = error instanceof Error ? error.message : String(error);
			paypalMessageError = true;
		} finally {
			paypalBusy = false;
			window.history.replaceState({}, '', '/account?view=settings');
		}
	}
	function openProjectEdit(project: Project) {
		detailProject = null;
		editProject = project;
		editValues = { title: project.title, category: project.category, description: project.description, budget: Number(project.budget) };
		editMessage = '';
	}
	async function saveProjectEdit() {
		if (!supabase || !user || !editProject) return;
		editBusy = true;
		editMessage = '';
		const { error } = await supabase.rpc('update_my_project', {
			p_project_id: editProject.id,
			p_title: editValues.title,
			p_category: editValues.category,
			p_description: editValues.description,
			p_budget: Number(editValues.budget),
		});
		editBusy = false;
		if (error) { editMessage = error.message; return; }
		editProject = null;
		await loadAccount(user);
	}
	async function deleteProject(project: Project) {
		if (!supabase || !user || !pendingDeleteProject) return;
		projectBusy = true;
		projectActionMessage = '';
		let error: Error | null = null;
		try { await deleteProjectWithAttachments(project.id); } catch (caught) {
			error = caught instanceof Error ? caught : new Error(String(caught));
		}
		projectBusy = false;
		if (error) { projectActionMessage = error.message; return; }
		pendingDeleteProject = null;
		detailProject = null;
		await loadAccount(user);
	}
	onMount(() => {
		if (!supabase) { loading = false; loginError = 'No se pudo conectar con el servicio.'; return; }
		let mounted = true;
		void supabase.auth.getSession().then(({ data }) => {
			if (!mounted) return;
			user = data.session?.user ?? null;
			if (new URLSearchParams(window.location.search).get('view') === 'settings') view = 'settings';
			loading = false;
			if (user) {
				void loadAccount(user);
				void finishPayPalReturn(user);
			}
		});
		const { data } = supabase.auth.onAuthStateChange((_event, session) => {
			window.setTimeout(() => {
				if (!mounted) return;
				user = session?.user ?? null;
				if (user) void loadAccount(user);
				else { projects = []; }
			}, 0);
		});
		return () => { mounted = false; data.subscription.unsubscribe(); };
	});
</script>

<svelte:head><title>{tr('Mi cuenta', 'My account')} — 549Work</title><meta name="description" content={tr('Administra tu perfil, preferencias y proyectos en 549Work.', 'Manage your profile, preferences, and projects on 549Work.')} /></svelte:head>
<main class="account-page">
	<section class="intro"><div class="eyebrow">{tr('TU ESPACIO EN 549WORK', 'YOUR 549WORK SPACE')}</div><h1>{tr('Mi cuenta', 'My account')}</h1><p class="account-breadcrumb">{tr('Mi cuenta', 'My account')} <span>→</span> {view === 'profile' ? tr('Perfil', 'Profile') : view === 'settings' ? tr('Configuración', 'Settings') : view === 'projects' ? tr('Mis proyectos', 'My projects') : tr('Historial', 'History')}</p></section>
	{#if loading}<div class="account-card loading">{tr('Comprobando tu sesión…', 'Checking your session…')}</div>
	{:else if !user}
		<section class="account-card login-panel"><h2>{tr('Inicia sesión para ver tu cuenta', 'Sign in to view your account')}</h2><p>{tr('Usa Google para administrar tu perfil, proyectos y preferencias.', 'Use Google to manage your profile, projects, and preferences.')}</p><button class="primary-button" onclick={signIn}>{tr('Continuar con Google', 'Continue with Google')}</button>{#if loginError}<p class="error">{loginError}</p>{/if}</section>
	{:else}
		<div class="account-layout">
			<aside class="account-sidebar"><nav class="side-navigation" aria-label="Secciones de Mi cuenta">
				{#each [{id:'profile',icon:'♙',label:tr('Perfil','Profile')},{id:'settings',icon:'⚙',label:tr('Configuración','Settings')},{id:'projects',icon:'▤',label:tr('Mis proyectos','My projects')},{id:'history',icon:'◷',label:tr('Historial','History')}] as item}
					<button class="side-item" class:selected={view === item.id} onclick={() => { view = item.id; }}><span>{item.icon}</span><span class="side-label">{item.label}</span>{#if item.id === 'projects'}<b class="side-count">{projects.filter((project) => !historyStatuses.includes(project.status)).length}</b>{:else if item.id === 'history'}<b class="side-count">{projects.filter((project) => historyStatuses.includes(project.status)).length}</b>{/if}</button>
				{/each}
			</nav></aside>
			<section class="account-card">
				{#if view === 'projects' || isHistory}
					<section class="projects-panel"><div class="projects-panel-top"><h2>{isHistory ? tr('Historial', 'History') : tr('Mis proyectos', 'My projects')}</h2></div>
						{#if projectError}<p class="error">{projectError}</p>{:else if !currentProjects.length}<p class="account-projects-status">{isHistory ? tr('Todavía no tienes proyectos en el historial.', 'You have no projects in your history yet.') : tr('No tienes proyectos activos.', 'You have no active projects.')}</p>
						{:else}<p class="account-projects-status">{currentProjects.length} {currentProjects.length === 1 ? tr('proyecto', 'project') : tr('proyectos', 'projects')}</p><div class="account-projects-list">
							{#each currentProjects as project (project.id)}
								{@const closed = ['cancelled', 'closed'].includes(project.status)}
								{@const stageIndex = project.status === 'completed' ? 3 : project.status === 'in_progress' ? 2 : ['awaiting_payment', 'in_progress'].includes(project.status) ? 1 : 0}
								<article class="account-project">
									<div class="account-project-meta"><span class="account-project-category">{categoryLabel(project.category || tr('Proyecto', 'Project'))}</span><span class="account-project-state" class:open={project.status === 'open'}>{statusLabel(project.status)}</span></div>
									<h3>{project.title}</h3><p class="account-project-summary">{project.description}</p>
									<div class="account-project-footer"><strong>{money(Number(project.budget), project.currency)}</strong><span>{tr('Publicado el', 'Posted on')} {new Date(project.created_at).toLocaleDateString(localeState.current === 'en' ? 'en-US' : 'es')}</span></div>
									<div class="account-project-progress" class:cancelled={closed} aria-label={`Estado: ${statusLabel(project.status)}`}>
										<div class="progress-track"><span style={`width:${closed ? 0 : stageIndex / 3 * 100}%`}></span></div>
										<div class="progress-labels">{#each projectStages as stage, index}<span class:reached={!closed && index <= stageIndex}>{stage}</span>{/each}</div>
										{#if project.status === 'awaiting_payment'}<small>{tr('Esperando confirmación del pago inicial.', 'Waiting for initial payment confirmation.')}</small>{:else if closed}<small>{statusLabel(project.status)}</small>{/if}
									</div>
									{#if project.status === 'open' && project.owner_id === user.id && accountType === 'client'}
										<div class="account-project-actions"><button class="edit-project-action" onclick={() => openProjectEdit(project)}>{tr('Editar publicación', 'Edit post')}</button><button class="delete-project-action" disabled={projectBusy} onclick={() => { pendingDeleteProject = project; }}>{projectBusy ? tr('Eliminando…', 'Deleting…') : tr('Eliminar publicación', 'Delete post')}</button></div>
									{/if}
									<button class="view-project-button" onclick={() => detailProject = project}>{tr('Ver publicación completa', 'View full post')}</button>
								</article>
							{/each}
						</div>{/if}
						{#if projectActionMessage}<p class="error" role="alert">{projectActionMessage}</p>{/if}
					</section>
				{:else if view === 'profile'}
					<div class="section-heading"><div class="eyebrow">{tr('TU INFORMACIÓN', 'YOUR INFORMATION')}</div><h2>{tr('Perfil', 'Profile')}</h2><p>{tr('Completa tus datos básicos para que podamos identificarte y contactarte.', 'Add your basic details so we can identify and contact you.')}</p></div>
					<form onsubmit={saveProfile}><div class="profile-fields"><label>{tr('Nombre completo', 'Full name')}<input bind:value={profile.full_name} autocomplete="name" maxlength="100" required placeholder={tr('Tu nombre', 'Your name')} /></label><label>{tr('Correo electrónico', 'Email')}<input value={user.email ?? ''} type="email" disabled /></label><label>{tr('Teléfono', 'Phone')} <span class="optional">({tr('opcional', 'optional')})</span><input bind:value={profile.phone} type="tel" autocomplete="tel" maxlength="30" placeholder="+1 555 000 0000" /></label><label>{tr('País', 'Country')} <span class="optional">({tr('opcional', 'optional')})</span><select bind:value={profile.country}><option value="">{tr('Selecciona tu país', 'Select your country')}</option>{#each countries as country}<option>{country}</option>{/each}</select></label><label class="profile-wide">{tr('Sobre mí', 'About me')} <span class="optional">({tr('opcional', 'optional')})</span><textarea bind:value={profile.bio} rows="4" maxlength="500" placeholder={tr('Cuéntanos brevemente sobre ti', 'Tell us a little about yourself')}></textarea></label></div><button class="primary-button" disabled={savingProfile}>{savingProfile ? tr('Guardando…', 'Saving…') : tr('Guardar perfil', 'Save profile')}</button><p class="save-message">{profileMessage}</p></form>
				{:else}
					<form onsubmit={saveMode}><fieldset><legend>{tr('Tipo de cuenta', 'Account type')}</legend><label class="mode-option"><input type="radio" bind:group={accountType} value="client" /><span class="mode-icon">⌂</span><span class="mode-copy"><strong>{tr('Cliente', 'Client')}</strong><small>{tr('Puedo publicar y administrar pedidos.', 'I can post and manage projects.')}</small></span></label>{#if freelanceAllowed}<label class="mode-option"><input type="radio" bind:group={accountType} value="freelancer" /><span class="mode-icon">✳</span><span class="mode-copy"><strong>{tr('Solo freelance', 'Freelancer only')}</strong><small>{tr('No puedo publicar ni editar pedidos; puedo trabajar en los proyectos que acepte 549Work.', 'I cannot post or edit projects; I can work on projects accepted by 549Work.')}</small></span></label>{/if}</fieldset><div class="notice">{accountType === 'freelancer' ? tr('Tus pedidos ya publicados seguirán visibles. Para administrarlos o publicar nuevos, vuelve a modo Cliente.', 'Your existing posts remain visible. Switch back to Client to manage or post projects.') : tr('En modo Cliente puedes publicar y editar pedidos. Si cambias a Solo freelance, los pedidos abiertos que ya publicaste seguirán visibles.', 'As a Client, you can post and edit projects. If you switch to Freelancer only, your open posts will remain visible.')}</div><button class="primary-button" disabled={savingMode}>{savingMode ? tr('Guardando…', 'Saving…') : tr('Guardar modo', 'Save account type')}</button><p class="save-message">{modeMessage}</p></form>
					{#if freelanceAllowed}<section class="budget-visibility"><div><h2>{tr('Precios de los proyectos', 'Project budgets')}</h2><p>{showProjectBudgets ? tr('Visibles para todos los visitantes.', 'Visible to all visitors.') : tr('Ocultos al público; solo tú puedes verlos.', 'Hidden from the public; only you can see them.')}</p></div><button class="primary-button" disabled={savingBudgetVisibility} aria-pressed={showProjectBudgets} onclick={() => void toggleProjectBudgetVisibility()}>{savingBudgetVisibility ? tr('Guardando…', 'Saving…') : showProjectBudgets ? tr('Ocultar al público', 'Hide from public') : tr('Mostrar al público', 'Show publicly')}</button>{#if budgetVisibilityMessage}<p class="save-message" role="status">{budgetVisibilityMessage}</p>{/if}</section>
					<section class="budget-visibility paypal-setup"><div><h2>{tr('Cuenta PayPal receptora', 'PayPal receiving account')}</h2><p>{paypalOnboarded ? tr('Conectada y habilitada para recibir pagos.', 'Connected and enabled to receive payments.') : tr('Conecta PayPal para aceptar trabajos y recibir los anticipos.', 'Connect PayPal to accept projects and receive deposits.')}</p></div><div class="paypal-actions"><label class="paypal-consent"><input type="checkbox" bind:checked={paypalConsent} /><span>{tr('Autorizo a 549Work a solicitar a PayPal permisos de pago y reembolso para procesar los pagos de los proyectos.', 'I authorize 549Work to request PayPal payment and refund permissions to process project payments.')}</span></label><button class="primary-button" disabled={paypalBusy || !paypalConsent} onclick={() => void connectPayPal()}>{paypalBusy ? tr('Conectando…', 'Connecting…') : paypalOnboarded ? tr('Volver a conectar PayPal', 'Reconnect PayPal') : tr('Conectar con PayPal', 'Connect with PayPal')}</button></div>{#if paypalMessage}<p class="save-message" class:error={paypalMessageError} role="status">{paypalMessage}</p>{/if}</section>{/if}
				{/if}
			</section>
		</div>
	{/if}
</main>
{#if detailProject}
	{@const detailClosed = ['cancelled', 'closed'].includes(detailProject.status)}
	{@const detailStageIndex = detailProject.status === 'completed' ? 3 : detailProject.status === 'in_progress' ? 2 : ['awaiting_payment', 'in_progress'].includes(detailProject.status) ? 1 : 0}
	<div class="account-edit-overlay" role="presentation" onclick={(event) => { if (event.target === event.currentTarget) detailProject = null; }}>
		<div class="account-edit-dialog project-detail-dialog" role="dialog" aria-modal="true" aria-labelledby="project-detail-title" tabindex="-1">
			<button type="button" class="account-edit-close" aria-label={tr('Cerrar', 'Close')} onclick={() => detailProject = null}>×</button>
			<div class="eyebrow">{categoryLabel(detailProject.category)} · {statusLabel(detailProject.status)}</div>
			<h2 id="project-detail-title">{detailProject.title}</h2>
			<p class="detail-description">{detailProject.description}</p>
			<div class="account-project-footer"><strong>{money(Number(detailProject.budget), detailProject.currency)}</strong><span>{tr('Publicado el', 'Posted on')} {new Date(detailProject.created_at).toLocaleDateString(localeState.current === 'en' ? 'en-US' : 'es')}</span></div>
			<div class="account-project-progress" class:cancelled={detailClosed} aria-label={`Estado: ${statusLabel(detailProject.status)}`}>
				<div class="progress-track"><span style={`width:${detailClosed ? 0 : detailStageIndex / 3 * 100}%`}></span></div>
				<div class="progress-labels">{#each projectStages as stage, index}<span class:reached={!detailClosed && index <= detailStageIndex}>{stage}</span>{/each}</div>
				{#if detailProject.status === 'awaiting_payment'}<small>{tr('Esperando confirmación del pago inicial.', 'Waiting for initial payment confirmation.')}</small>{:else if detailClosed}<small>{statusLabel(detailProject.status)}</small>{/if}
			</div>
			{#if detailProject.status === 'open' && detailProject.owner_id === user?.id && accountType === 'client'}
				<div class="account-project-actions"><button class="edit-project-action" onclick={() => openProjectEdit(detailProject!)}>{tr('Editar publicación', 'Edit post')}</button><button class="delete-project-action" disabled={projectBusy} onclick={() => { pendingDeleteProject = detailProject; detailProject = null; }}>{projectBusy ? tr('Eliminando…', 'Deleting…') : tr('Eliminar publicación', 'Delete post')}</button></div>
			{/if}
		</div>
	</div>
{/if}
{#if pendingDeleteProject}<div class="account-edit-overlay"><div class="delete-confirm-dialog" role="alertdialog" aria-modal="true" aria-labelledby="delete-project-title" aria-describedby="delete-project-description" tabindex="-1"><div class="delete-confirm-icon">!</div><h2 id="delete-project-title">{tr('¿Eliminar publicación?', 'Delete post?')}</h2><p id="delete-project-description">{tr('Vas a eliminar', 'You are about to delete')} “{pendingDeleteProject.title}”. {tr('Se borrarán también sus archivos adjuntos. Esta acción no se puede deshacer.', 'Its attachments will also be deleted. This action cannot be undone.')}</p><div class="account-edit-actions"><button type="button" class="edit-project-action" disabled={projectBusy} onclick={() => pendingDeleteProject = null}>{tr('Cancelar', 'Cancel')}</button><button type="button" class="delete-confirm-button" disabled={projectBusy} onclick={() => void deleteProject(pendingDeleteProject!)}>{projectBusy ? tr('Eliminando…', 'Deleting…') : tr('Eliminar publicación', 'Delete post')}</button></div>{#if projectActionMessage}<p class="error" role="alert">{projectActionMessage}</p>{/if}</div></div>{/if}
{#if editProject}<div class="account-edit-overlay"><section class="account-edit-dialog"><button type="button" class="account-edit-close" aria-label={tr('Cerrar', 'Close')} onclick={() => editProject = null}>×</button><div class="eyebrow">{tr('EDITAR PUBLICACIÓN', 'EDIT POST')}</div><h2>{tr('Actualiza tu proyecto', 'Update your project')}</h2><form onsubmit={(event) => { event.preventDefault(); void saveProjectEdit(); }}><label>{tr('Título', 'Title')}<input bind:value={editValues.title} minlength="8" maxlength="160" required /></label><label>{tr('Categoría', 'Category')}<select bind:value={editValues.category} required>{#each categories as category}<option value={category}>{categoryLabel(category)}</option>{/each}</select></label><label>{tr('Presupuesto (USD)', 'Budget (USD)')}<input bind:value={editValues.budget} type="number" min="1" max="10000000" step="0.01" required /></label><label>{tr('Descripción', 'Description')}<textarea bind:value={editValues.description} minlength="20" maxlength="5000" rows="7" required></textarea></label><div class="account-edit-actions"><button type="button" class="edit-project-action" onclick={() => editProject = null}>{tr('Cancelar', 'Cancel')}</button><button type="submit" class="save-project-button" disabled={editBusy}>{editBusy ? tr('Guardando…', 'Saving…') : tr('Guardar cambios', 'Save changes')}</button></div>{#if editMessage}<p class="error" role="alert">{editMessage}</p>{/if}</form></section></div>{/if}

<style>
	.account-breadcrumb{display:flex;align-items:center;gap:8px;margin-top:8px!important;color:#718076!important;font-size:12px!important}.account-breadcrumb span{color:#14a800;font-weight:700}
	.account-page{--green:#14a800;--ink:#203128;--muted:#6b786f;--line:#e4eae5;max-width:1180px;margin:auto;padding:0 30px 70px;color:var(--ink)}.intro{padding:42px 0 22px}.eyebrow{color:#64736a;font:10px monospace;letter-spacing:1px}.intro h1{margin:12px 0 8px;color:#193728;font-size:34px;letter-spacing:-1px}.intro p{margin:0;color:var(--muted);font-size:14px;line-height:1.6}.account-layout{display:grid;grid-template-columns:250px minmax(0,1fr);gap:22px;align-items:start}.side-navigation{position:sticky;top:94px;display:grid;gap:6px;border:1px solid var(--line);border-radius:14px;background:#fff;padding:10px;box-shadow:0 5px 18px #173b2908}.side-item{display:flex;align-items:center;gap:11px;border:0;border-radius:9px;background:transparent;padding:13px 12px;color:#5f6e63;font-size:12px;font-weight:600;text-align:left;cursor:pointer}.side-item>span:first-child{display:grid;width:25px;height:25px;place-items:center;border-radius:7px;background:#f1f5f1;color:#758378;font-size:15px}.side-item.selected,.side-item:hover{background:#eff8ed;color:#21851a}.side-label{flex:1}.side-count{min-width:22px;border-radius:99px;background:#eef3ee;padding:4px 7px;text-align:center}.account-card{min-height:270px;border:1px solid var(--line);border-radius:15px;background:white;padding:28px;box-shadow:0 6px 22px #173b2908}.loading{color:var(--muted)}.login-panel h2{margin:0 0 8px;font-size:19px}.login-panel>p,.section-heading p{color:var(--muted);font-size:12px}.section-heading{margin-bottom:22px}.section-heading h2,.projects-panel-top h2{margin:8px 0;color:#193728;font-size:23px}.profile-fields{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px;margin-bottom:20px}.profile-fields label{display:grid;gap:7px;color:#4f5f54;font-size:12px;font-weight:600}.profile-fields input,.profile-fields select,.profile-fields textarea{width:100%;height:44px;border:1px solid #dce5de;border-radius:8px;background:#fff;padding:0 12px;color:#293a30;font:13px 'DM Sans',Arial,sans-serif}.profile-fields textarea{height:auto;resize:vertical;min-height:95px;padding:12px}.profile-fields input:disabled{background:#f5f7f5;color:#7a877e}.profile-wide{grid-column:1/-1}.optional{color:#89948c;font-size:10px;font-weight:400}.primary-button{border:0;border-radius:999px;background:var(--green);padding:13px 19px;color:#fff;font-size:12px;font-weight:700;cursor:pointer}.primary-button:disabled{opacity:.6}.save-message{color:#16850d;font-size:12px}.error{color:#b42318;font-size:12px}.projects-panel-top{display:flex;align-items:center;justify-content:space-between;gap:14px;margin-bottom:14px}.projects-panel-top h2{margin:0}.account-projects-status{color:#708076;font-size:12px}.account-projects-list{display:grid;gap:13px}.account-project{border:1px solid #e2eae3;border-radius:14px;background:linear-gradient(145deg,#fff,#fcfefc);padding:20px 22px;box-shadow:0 4px 15px #173b2908}.account-project-meta{display:flex;align-items:center;gap:8px}.account-project-category,.account-project-state{border-radius:99px;background:#f3f8f1;padding:5px 9px;color:#367b30;font-size:10px}.account-project-state{margin-left:auto;background:#f5f7f5;color:#627067}.account-project-state.open{background:#eff8ed;color:#21851a}.account-project h3{margin:14px 0 7px;font-size:18px}.account-project>p{display:-webkit-box;min-height:40px;margin:0;overflow:hidden;color:#69786e;font-size:12px;line-height:1.65;-webkit-box-orient:vertical;line-clamp:2;-webkit-line-clamp:2}.account-project-footer{display:flex;align-items:center;justify-content:space-between;gap:12px;margin-top:16px;border-top:1px solid #edf1ed;padding-top:13px}.account-project-footer strong{color:#16850e;font-size:15px}fieldset{display:grid;gap:12px;margin:0;border:0;padding:0}legend{margin-bottom:13px;font-size:14px;font-weight:700}.mode-option{display:flex;align-items:center;gap:13px;border:1px solid #e3eae4;border-radius:11px;padding:16px;cursor:pointer}.mode-option:has(input:checked){border-color:#70c466;background:#f5fbf3}.mode-option input{width:17px;height:17px;accent-color:#14a800}.mode-icon{display:grid;width:38px;height:38px;place-items:center;border-radius:10px;background:#eff8ed;color:#21851a;font-size:20px}.mode-copy{display:grid;gap:4px}.mode-copy strong{font-size:13px}.mode-copy small{color:var(--muted);font-size:11px;line-height:1.5}.notice{margin:16px 0;border-radius:9px;background:#f6faf5;padding:12px 14px;color:#65746a;font-size:11px;line-height:1.6}
	@media(max-width:760px){.account-page{padding:0 15px 45px}.intro{padding:30px 0 18px}.intro h1{font-size:28px}.account-layout{grid-template-columns:1fr;gap:13px}.side-navigation{position:static;grid-template-columns:repeat(4,minmax(0,1fr));gap:4px;padding:6px}.side-item{justify-content:center;gap:6px;padding:10px 5px;font-size:10px}.side-label{flex:none}.side-count{min-width:18px;padding:3px 5px}.account-card{min-height:0;padding:20px 16px}.profile-fields{grid-template-columns:1fr}.profile-wide{grid-column:auto}.projects-panel-top h2{font-size:20px}}
	@media(max-width:430px){.side-item{flex-direction:column;gap:3px}.side-label{font-size:9px}}
	.budget-visibility{display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap;margin-top:28px;border-top:1px solid var(--line);padding-top:22px}.budget-visibility h2{margin:0;color:#193728;font-size:16px}.budget-visibility>div p{margin:5px 0 0;color:var(--muted);font-size:12px}.budget-visibility .save-message{flex-basis:100%;margin:0}.paypal-setup{align-items:flex-start}.paypal-actions{display:grid;max-width:430px;gap:12px}.paypal-consent{display:flex;align-items:flex-start;gap:9px;color:#59685e;font-size:11px;line-height:1.5}.paypal-consent input{flex:0 0 auto;margin-top:2px;accent-color:#14a800}
	.account-project>p.account-project-summary{display:-webkit-box;min-height:0;margin:0;overflow:hidden;white-space:pre-wrap;overflow-wrap:anywhere;-webkit-box-orient:vertical;line-clamp:2;-webkit-line-clamp:2}.account-project-footer>span{color:var(--muted);font-size:11px}.view-project-button{width:100%;margin-top:13px;border:1px solid #cfe5ca;border-radius:8px;background:#f2f9f0;padding:10px 13px;color:#16850e;font-size:11px;font-weight:700;text-align:left;cursor:pointer}.account-project-progress{margin-top:16px;border:1px solid #e8eee8;border-radius:10px;background:#fbfdfb;padding:14px}.account-project-progress .progress-track{height:5px;margin:6px 7% 12px;border-radius:99px;background:#e7eee7;overflow:hidden}.account-project-progress .progress-track span{display:block;height:100%;border-radius:inherit;background:linear-gradient(90deg,#73c769,#14a800)}.progress-labels{display:grid;grid-template-columns:repeat(4,1fr);gap:3px;text-align:center}.progress-labels span{color:#98a39b;font-size:10px}.progress-labels span.reached{color:#21851a;font-weight:700}.account-project-progress>small{display:block;margin-top:10px;color:#9b6810;font-size:11px;text-align:center}.account-project-progress.cancelled .progress-labels span{opacity:.5}.account-project-actions,.account-edit-actions{display:flex;gap:9px;margin-top:14px}.account-project-actions button,.account-edit-actions button{border-radius:8px;padding:10px 13px;font-size:11px;font-weight:700;cursor:pointer}.edit-project-action{border:1px solid #cfe5ca;background:#f2f9f0;color:#16850e}.delete-project-action{border:1px solid #f0d0cc;background:#fff7f6;color:#b42318}.delete-project-action:disabled{opacity:.6;cursor:wait}.account-edit-overlay{position:fixed;z-index:1000;inset:0;display:grid;place-items:center;overflow:auto;background:#0d1b13a8;padding:20px}.account-edit-dialog{position:relative;width:min(100%,560px);max-height:90vh;overflow:auto;border-radius:16px;background:#fff;padding:28px;box-shadow:0 24px 70px #0003}.account-edit-dialog h2{margin:9px 0 20px;color:#193728}.account-edit-close{position:absolute;top:12px;right:14px;border:0;background:transparent;color:#526258;font-size:27px;cursor:pointer}.account-edit-dialog form{display:grid;gap:14px}.account-edit-dialog form>label{display:grid;gap:6px;color:#4f5f54;font-size:12px;font-weight:600}.account-edit-dialog input,.account-edit-dialog select,.account-edit-dialog textarea{width:100%;border:1px solid #dce5de;border-radius:8px;background:#fff;padding:11px 12px;color:#293a30;font:13px 'DM Sans',Arial,sans-serif}.account-edit-actions{position:sticky;bottom:-1px;justify-content:flex-end;background:#fff;padding:12px 0 0}.save-project-button{display:inline-flex;align-items:center;justify-content:center;min-height:40px;border:0;border-radius:999px;background:#14a800;padding:11px 17px;color:#fff;font-size:12px;font-weight:700;cursor:pointer}.save-project-button:disabled{opacity:.6;cursor:wait}.delete-confirm-dialog{width:min(100%,440px);border:0;border-radius:16px;background:#fff;padding:28px;box-shadow:0 24px 70px #0003}.delete-confirm-dialog h2{margin:12px 0 8px;color:#203128;font-size:20px}.delete-confirm-dialog>p{color:#68766d;font-size:13px;line-height:1.6}.delete-confirm-icon{display:grid;width:38px;height:38px;place-items:center;border-radius:50%;background:#fff0ee;color:#b42318;font-size:20px;font-weight:700}.delete-confirm-button{border:0;border-radius:8px;background:#b42318;padding:10px 14px;color:#fff;font-size:11px;font-weight:700;cursor:pointer}.delete-confirm-button:disabled{opacity:.6;cursor:wait}.account-edit-dialog .error{color:#b42318;font-size:12px}.project-detail-dialog .detail-description{white-space:pre-wrap;overflow-wrap:anywhere;color:#526258;font-size:13px;line-height:1.7}
</style>
