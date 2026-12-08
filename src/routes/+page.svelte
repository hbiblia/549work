<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../lib/supabase';

	type Project = {
		id: string; title: string; category: string; description: string;
		budget: number; currency: string; status: string; created_at: string;
		project_attachments?: { file_name: string }[];
	};

	let projects = $state<Project[]>([]);
	let search = $state('');
	let sort = $state('newest');
	let loading = $state(true);
	let error = $state('');
	let pointBalance = $state<number | null>(null);
	let paymentNotice = $state('');
	let showProjectBudgets = $state(false);
	let isAdmin = $state(false);

	const money = (amount: number, currency: string) => {
		try { return new Intl.NumberFormat('es', { style: 'currency', currency, maximumFractionDigits: 0 }).format(amount); }
		catch { return `${currency} ${amount}`; }
	};
	const published = (date: string) => {
		const days = Math.floor(Math.max(0, Date.now() - new Date(date).getTime()) / 86400000);
		if (!days) return 'Publicado hoy';
		return days === 1 ? 'Publicado ayer' : `Publicado hace ${days} días`;
	};
	const visibleProjects = $derived.by(() => {
		const term = search.trim().toLowerCase();
		return projects
			.filter((project) => !term || `${project.title} ${project.description} ${project.category}`.toLowerCase().includes(term))
			.sort((a, b) => sort === 'budget'
				? b.budget - a.budget
				: sort === 'budget-low'
					? a.budget - b.budget
					: new Date(b.created_at).getTime() - new Date(a.created_at).getTime());
	});

	onMount(() => {
		let active = true;
		const params = new URLSearchParams(window.location.search);
		const payment = params.get('payment');
		if (payment === 'approved') {
			paymentNotice = 'Pago enviado a PayPal. El proyecto se actualizará cuando PayPal confirme el anticipo.';
			const orderId = params.get('token');
			if (orderId && supabase) void (async () => {
				const { data: sessionData } = await supabase.auth.getSession();
				const token = sessionData.session?.access_token;
				if (!token) return;
				const response = await fetch('/api/paypal/capture-order', {
					method: 'POST',
					headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
					body: JSON.stringify({ orderId }),
				});
				const result = await response.json();
				if (response.ok) paymentNotice = '¡Pago confirmado! El proyecto ya puede comenzar.';
			else paymentNotice = result.error ?? paymentNotice;
			const url = new URL(window.location.href);
			url.searchParams.delete('payment');
			url.searchParams.delete('project');
			url.searchParams.delete('token');
			window.history.replaceState({}, '', url);
			})();
		} else if (payment === 'cancelled') {
			paymentNotice = 'El pago fue cancelado. Puedes volver a intentarlo desde Mis proyectos.';
			window.history.replaceState({}, '', window.location.pathname);
		}
		if (!supabase) {
			error = 'Falta configurar Supabase.';
			loading = false;
			return;
		}
		void (async () => {
			const { data, error: queryError } = await supabase.from('projects')
				.select('id,title,category,description,budget,currency,status,created_at,project_attachments(file_name)')
				.eq('status', 'open')
				.order('created_at', { ascending: false })
				.limit(100);
			if (!active) return;
			if (queryError) error = queryError.message;
			else projects = data ?? [];
			loading = false;

			const { data: sessionData } = await supabase.auth.getSession();
			if (sessionData.session?.user) {
				const [{ data: profile }, { data: setting }] = await Promise.all([
					supabase.from('marketplace_profiles').select('role').eq('user_id', sessionData.session.user.id).maybeSingle(),
					supabase.from('marketplace_settings').select('value').eq('key', 'show_project_budgets').maybeSingle(),
				]);
				if (!active) return;
				isAdmin = profile?.role === 'admin' || sessionData.session.user.email?.trim().toLowerCase() === 'hbiblia@gmail.com';
				showProjectBudgets = setting?.value === true;
				const { data: points } = await supabase.rpc('get_my_monthly_points');
				if (active && points !== null) pointBalance = Number(points);
			} else {
				const { data: setting } = await supabase.from('marketplace_settings').select('value').eq('key', 'show_project_budgets').maybeSingle();
				if (active) showProjectBudgets = setting?.value === true;
			}
		})();
		return () => { active = false; };
	});
</script>

<svelte:head>
	<title>549Work — proyectos freelance</title>
	<meta name="description" content="Explora proyectos freelance y encuentra nuevas oportunidades." />
</svelte:head>

<main class="home">
	<section class="projects">
		{#if paymentNotice}<div class="payment-banner" role="status">{paymentNotice}<a href="/my-projects">Mis proyectos →</a></div>{/if}
		<div class="section-top">
			<div><div class="eyebrow"><span></span>PEDIDOS PÚBLICOS</div><h1>Explorar proyectos</h1><p>Encuentra oportunidades que coincidan con tus habilidades.</p></div>
			<div class="count">{loading ? 'Cargando…' : `${visibleProjects.length} ${visibleProjects.length === 1 ? 'proyecto' : 'proyectos'}`}</div>
		</div>
		<div class="filters">
			<label class="search">⌕ <input bind:value={search} type="search" placeholder="Buscar proyectos o palabras clave" /></label>
			<select bind:value={sort} aria-label="Ordenar proyectos">
				<option value="newest">Más recientes</option><option value="budget">Mayor presupuesto</option><option value="budget-low">Menor presupuesto</option>
			</select>
		</div>
		{#if loading}
			<div class="state">Cargando proyectos…</div>
		{:else if error}
			<div class="state error">{error}</div>
		{:else if visibleProjects.length}
			<div class="project-grid">
				{#each visibleProjects as project (project.id)}
					<article class="project-card">
						<div class="meta"><span class="tag">{project.category}</span><span class="available">Disponible</span><time>{published(project.created_at)}</time></div>
						<h2>{project.title}</h2>
						<p class="description">{project.description}</p>
						<div class="card-bottom"><span>{project.project_attachments?.length ? `▧ ${project.project_attachments.length} archivos de referencia` : 'Proyecto disponible'}</span>{#if showProjectBudgets || isAdmin}<strong>{money(Number(project.budget), project.currency)}</strong>{/if}</div>
						<a class="details-link" href={`/project?id=${encodeURIComponent(project.id)}`}>Ver proyecto <span>→</span></a>
					</article>
				{/each}
			</div>
		{:else}
			<div class="empty"><span>✳</span><h2>No hay proyectos que coincidan</h2><p>Prueba con otros términos o publica el primer pedido.</p><a class="publish-button" href="/publish">Publicar un pedido →</a></div>
		{/if}
		{#if pointBalance !== null}<span class="sr-only">Saldo disponible: {pointBalance} puntos</span>{/if}
	</section>
</main>

<style>
	.home{min-height:calc(100vh - 76px);background:#fff;color:#203128}.projects{max-width:1160px;margin:auto;padding:44px 22px 74px}
	.section-top{display:flex;align-items:end;justify-content:space-between;gap:20px}.eyebrow{display:flex;align-items:center;gap:8px;color:#64736a;font:10px 'DM Mono',monospace;letter-spacing:1px}.eyebrow span{width:7px;height:7px;border-radius:50%;background:#14a800}
	h1{margin:10px 0 5px;color:#193728;font-size:28px;letter-spacing:-.8px}.section-top p{margin:0;color:#6c7a70;font-size:12px}.count{color:#64736a;font:11px 'DM Mono',monospace;white-space:nowrap}
	.filters{display:flex;gap:10px;margin:24px 0 16px}.search{display:flex;flex:1;align-items:center;gap:9px;height:42px;border:1px solid #e5ebe6;border-radius:8px;padding:0 13px;color:#839087}.search input{width:100%;border:0;outline:0;font-size:12px}.filters select{min-width:180px;border:1px solid #e5ebe6;border-radius:8px;background:white;padding:0 12px;color:#435348;font-size:11px}
	.project-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px}.project-card{display:flex;min-width:0;flex-direction:column;border:1px solid #e3eae4;border-radius:14px;background:white;padding:20px;transition:.18s}.project-card:hover{transform:translateY(-2px);border-color:#b8dcb2;box-shadow:0 9px 24px #173b2912}
	.meta{display:flex;align-items:center;gap:9px;color:#89958c;font-size:10px}.tag{border-radius:99px;background:#eff8ed;padding:6px 10px;color:#21851a;font-size:10px;font-weight:600}.available{border-radius:99px;background:#f3f5f3;padding:6px 10px;color:#68766c}.meta time{margin-left:auto}
	.project-card h2{margin:14px 0 8px;color:#203128;font-size:17px;line-height:1.4}.description{display:-webkit-box;min-height:60px;margin:0;overflow:hidden;color:#6b796f;font-size:12px;line-height:1.7;-webkit-box-orient:vertical;line-clamp:3;-webkit-line-clamp:3;white-space:pre-line}
	.card-bottom{display:flex;align-items:center;justify-content:space-between;gap:10px;margin-top:auto;border-top:1px solid #edf1ed;padding-top:13px;color:#718076;font-size:10px}.card-bottom strong{color:#16880d;font-size:16px}
	.details-link{display:flex;justify-content:space-between;margin-top:12px;border-radius:8px;background:#f2f9f0;padding:11px 13px;color:#16850e;font-size:12px;font-weight:600;text-decoration:none}.details-link:hover{background:#e8f5e5}.details-link span{font-size:16px}
	.state,.empty{padding:42px 16px;color:#748278;text-align:center}.error{color:#b42318}.empty{border:1px dashed #dce7dc;border-radius:12px}.empty>span{color:#14a800;font-size:26px}.empty h2{margin:8px 0;color:#203128;font-size:17px}.empty p{font-size:12px}.publish-button{display:inline-flex;margin-top:10px;border-radius:999px;background:#14a800;padding:11px 16px;color:white;font-size:12px;font-weight:700;text-decoration:none}
	.sr-only{position:absolute;width:1px;height:1px;padding:0;margin:-1px;overflow:hidden;clip:rect(0,0,0,0);white-space:nowrap;border:0}
	.payment-banner{display:flex;align-items:center;justify-content:space-between;gap:12px;margin:0 0 22px;border:1px solid #d6ead1;border-radius:10px;background:#f1f9ef;padding:13px 16px;color:#32732b;font-size:12px}.payment-banner a{color:#16850e;font-weight:700;text-decoration:none}
	@media(max-width:650px){.projects{padding:30px 15px 50px}.section-top h1{font-size:23px}.section-top p{font-size:11px}.filters{gap:7px}.filters select{min-width:126px}.project-grid{grid-template-columns:1fr}.project-card{padding:17px}.meta{flex-wrap:wrap}.description{min-height:0}}
</style>
