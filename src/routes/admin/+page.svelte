<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../../lib/supabase';

	type Proposal = { id: string; project_id: string; professional_id: string; message: string; projects: { title: string; status: string } };
	let loading = $state(true);
	let status = $state('Comprobando acceso…');
	let proposals = $state<Proposal[]>([]);
	let percentages = $state<Record<string, number>>({});
	let busy = $state('');

	async function load() {
		if (!supabase) { status = 'Falta configurar Supabase.'; loading = false; return; }
		const { data: session } = await supabase.auth.getSession();
		if (!session.session) { status = 'Inicia sesión con tu cuenta administradora.'; loading = false; return; }
		const { data: profile, error: profileError } = await supabase.from('marketplace_profiles').select('role').eq('user_id', session.session.user.id).maybeSingle();
		if (profileError || profile?.role !== 'admin') { status = 'No tienes permisos de administrador.'; loading = false; return; }
		const { data, error } = await supabase.from('project_interests').select('id,project_id,professional_id,message,projects!inner(id,title,budget,currency,status)').eq('status', 'pending').eq('projects.status', 'open').order('created_at', { ascending: true });
		if (error) status = error.message;
		else {
			proposals = (data ?? []) as unknown as Proposal[];
			status = proposals.length ? `${proposals.length} propuesta${proposals.length === 1 ? '' : 's'} pendiente${proposals.length === 1 ? '' : 's'}.` : 'No hay propuestas pendientes.';
		}
		loading = false;
	}
	async function accept(proposal: Proposal) {
		if (!supabase) return;
		busy = proposal.id;
		const { data, error } = await supabase.rpc('admin_accept_project', {
			p_project_id: proposal.project_id,
			p_professional_id: proposal.professional_id,
			p_initial_payment_percent: percentages[proposal.id] ?? 50,
		});
		busy = '';
		if (error) { status = error.message; return; }
		status = `Proyecto asignado. Anticipo solicitado: ${data?.[0]?.out_payment_amount ?? ''} ${data?.[0]?.out_currency ?? ''}. El cliente podrá pagarlo en “Mis proyectos”.`;
		await load();
	}
	onMount(() => { void load(); });
</script>

<svelte:head><title>Administración — 549Work</title></svelte:head>
<main class="admin"><section class="heading"><div class="eyebrow">ADMINISTRACIÓN</div><h1>Revisa las propuestas</h1><p>Al asignar un profesional, decide si el cliente paga un anticipo del 50% o el total. El proyecto comienza al confirmarse el pago.</p></section><div class="status" aria-live="polite">{status}</div>
	{#if loading}<p>Comprobando…</p>{:else}<div class="proposals">{#each proposals as item (item.id)}<article class="proposal"><div class="category">{item.projects.title}</div><p>{item.message}</p><div class="professional">Profesional: <code>{item.professional_id}</code></div><div class="accept-row"><label>Pago inicial<select bind:value={percentages[item.id]}><option value={50}>50% del presupuesto</option><option value={100}>100% del presupuesto</option></select></label><button class="accept" disabled={busy === item.id} onclick={() => void accept(item)}>{busy === item.id ? 'Asignando…' : 'Asignar y solicitar pago'}</button></div></article>{/each}</div>{/if}
</main>
<style>
	.admin{max-width:900px;margin:auto;padding:25px 20px 70px;color:#213329}.heading{padding:36px 0 18px}.eyebrow{font:10px monospace;letter-spacing:1px;color:#66746a}.heading h1{font-size:31px;letter-spacing:-1px;margin:9px 0}.heading p,.status{font-size:12px;line-height:1.6;color:#6b796f}.proposals{display:grid;gap:12px}.proposal{border:1px solid #e3eae4;border-radius:11px;padding:17px}.category{font-size:14px;font-weight:700}.proposal>p{font-size:12px;line-height:1.6;color:#56655b;white-space:pre-line}.professional{font-size:10px;color:#6c796f}.accept-row{display:flex;align-items:end;gap:12px;margin-top:15px;border-top:1px solid #edf0ed;padding-top:13px}.accept-row label{display:grid;gap:6px;font-size:11px;font-weight:600;flex:1}.accept-row select{height:37px;border:1px solid #dfe7df;border-radius:7px;padding:0 9px;background:white}.accept{border:0;border-radius:99px;background:#14a800;color:white;padding:12px 16px;font-size:11px;font-weight:600;cursor:pointer}.accept:disabled{opacity:.6}@media(max-width:560px){.admin{padding:18px 14px}.accept-row{align-items:stretch;flex-direction:column}.accept{width:100%}.heading h1{font-size:27px}}
</style>
