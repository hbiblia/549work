<script lang="ts">
	import { onMount } from 'svelte';
	import { page } from '$app/state';
	import { supabase } from '../supabase';
	import { localeState, setLocale, tr } from '../locale.svelte';
	import type { User } from '@supabase/supabase-js';

	let user = $state<User | null>(null);
	let authReady = $state(false);
	let notices = $state<any[]>([]);
	let isOpen = $state(false);
	let toastMessage = $state('');
	let toastKind = $state<'success' | 'info'>('success');
	let toastTimer: ReturnType<typeof setTimeout>;
	let channel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null;
	let authSubscription: { unsubscribe: () => void } | null = null;
	let subscriptionUserId = '';
	const points = $derived(page.url.searchParams.get('points'));
	const userName = $derived(user?.user_metadata?.full_name || user?.user_metadata?.name || user?.email?.split('@')[0] || 'Usuario');

	function toast(message: string, kind: 'success' | 'info' = 'success') {
		toastMessage = message;
		toastKind = kind;
		clearTimeout(toastTimer);
		toastTimer = setTimeout(() => { toastMessage = ''; }, 4500);
	}

	async function loadNotifications() {
		if (!supabase || !user) return;
		const { data } = await supabase.from('project_notifications')
			.select('id,project_id,type,title,message,created_at,read_at')
			.eq('recipient_id', user.id)
			.order('created_at', { ascending: false })
			.limit(15);
		notices = data ?? [];
	}

	async function openNotice(notice: any) {
		if (supabase && !notice.read_at) {
			await supabase.from('project_notifications')
				.update({ read_at: new Date().toISOString() })
				.eq('id', notice.id);
		}
		window.location.assign(`/my-projects?notification=${encodeURIComponent(notice.id)}#${encodeURIComponent(notice.project_id)}`);
	}

	async function signOut() {
		if (supabase) await supabase.auth.signOut();
		user = null;
		window.location.assign('/');
	}

	onMount(() => {
		setLocale(window.localStorage.getItem('549work-locale') === 'en' ? 'en' : 'es');
		const handleToast = (event: Event) => {
			const detail = (event as CustomEvent<{ message?: string; kind?: 'success' | 'info' }>).detail;
			if (detail?.message) toast(detail.message, detail.kind);
		};
		window.addEventListener('549work:toast', handleToast);
		if (supabase) {
			void supabase.auth.getSession().then(({ data }) => {
				user = data.session?.user ?? null;
				authReady = true;
				if (user) {
					void loadNotifications();
					subscribeNotifications(user.id);
				}
			});
			const { data: authListener } = supabase.auth.onAuthStateChange((_event, session) => {
				window.setTimeout(() => {
					const previousUserId = user?.id;
					user = session?.user ?? null;
					authReady = true;
					if (user) void loadNotifications();
					else notices = [];
					if (user?.id !== previousUserId) {
						if (channel) void supabase!.removeChannel(channel);
						channel = null;
						subscriptionUserId = '';
						if (user) subscribeNotifications(user.id);
					}
				}, 0);
			});
			return () => {
				window.removeEventListener('549work:toast', handleToast);
				authListener.subscription.unsubscribe();
				if (channel && supabase) void supabase.removeChannel(channel);
				clearTimeout(toastTimer);
			};
		}
		return () => {
			window.removeEventListener('549work:toast', handleToast);
			clearTimeout(toastTimer);
		};
	});

	function subscribeNotifications(userId: string) {
		if (!supabase || subscriptionUserId === userId) return;
		subscriptionUserId = userId;
		channel = supabase.channel(`notifications-${userId}`)
			.on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'project_notifications', filter: `recipient_id=eq.${userId}` }, (payload) => {
				const notification = payload.new as { title?: string };
				toast(notification.title || 'Nueva notificación', 'info');
				void loadNotifications();
			})
			.subscribe();
	}
</script>

<svelte:head>
	<title>{tr('549Work — proyectos freelance', '549Work — freelance projects')}</title>
	<meta name="description" content={tr('Explora proyectos y encuentra nuevas oportunidades en 549Work.', 'Explore projects and find new opportunities on 549Work.')} />
</svelte:head>

<header class="site-header">
	<div class="site-brand">
		<a class="brand-image-link" href="https://549gamestudio.com/" aria-label="549 Game Studio">
			<img src="/brand-logo.png" alt="549 Game Studio" onerror={(event) => {
				const image = event.currentTarget as HTMLImageElement;
				image.hidden = true;
			}} />
		</a>
		<a class="brand-copy" href="https://work.549gamestudio.com/" aria-label="Ir al inicio de 549Work">
			<span class="brand-word"><span class="brand-black">5</span><span class="brand-red">4</span><span class="brand-black">9</span><span class="brand-green">.Work</span></span>
			<small>549.GameStudio</small>
		</a>
	</div>
	<nav class="site-nav" aria-label={tr('Navegación principal', 'Main navigation')}>
		<a href="/" class:active={page.url.pathname === '/' || page.url.pathname === '/project'} aria-current={page.url.pathname === '/' || page.url.pathname === '/project' ? 'page' : undefined}>{tr('Inicio', 'Home')}</a>
		<a class="personal-projects-link" href="/proyectos" class:active={page.url.pathname.startsWith('/proyectos')} aria-current={page.url.pathname.startsWith('/proyectos') ? 'page' : undefined}>{tr('Proyectos personales', 'Personal projects')}<span class="crown" aria-hidden="true">♛</span></a>
		<a href="/account" class:active={page.url.pathname.startsWith('/account') || page.url.pathname.startsWith('/my-projects') || page.url.pathname.startsWith('/admin')} aria-current={page.url.pathname.startsWith('/account') || page.url.pathname.startsWith('/my-projects') || page.url.pathname.startsWith('/admin') ? 'page' : undefined}>{tr('Mi cuenta', 'My account')}</a>
		{#if points}<span class="points-pill">{points} {tr('puntos', 'points')}</span>{/if}
		<a class="publish-link" href="/publish" class:active={page.url.pathname.startsWith('/publish')} aria-current={page.url.pathname.startsWith('/publish') ? 'page' : undefined}><span>{tr('Publicar un pedido', 'Post a project')}</span><b>＋</b></a>
		<div class="locale-switch" aria-label={tr('Idioma', 'Language')}><button class:chosen={localeState.current === 'es'} aria-pressed={localeState.current === 'es'} onclick={() => setLocale('es')}>ES</button><span>/</span><button class:chosen={localeState.current === 'en'} aria-pressed={localeState.current === 'en'} onclick={() => setLocale('en')}>EN</button></div>
		{#if authReady && user}<span class="user-name" title={userName}>{userName}</span><button type="button" class="signout" onclick={signOut}>{tr('Salir', 'Sign out')}</button>{/if}
		{#if user}
			<div class="notification-wrap">
				<button class="notification-button" type="button" aria-label={tr('Notificaciones', 'Notifications')} aria-expanded={isOpen} onclick={() => { isOpen = !isOpen; if (isOpen) void loadNotifications(); }}>
					<span aria-hidden="true">♧</span>
					{#if notices.filter((notice) => !notice.read_at).length}<i>{notices.filter((notice) => !notice.read_at).length}</i>{/if}
				</button>
				{#if isOpen}
					<section class="notification-panel" aria-label={tr('Notificaciones', 'Notifications')}>
						<div class="notification-panel-heading"><strong>{tr('Notificaciones', 'Notifications')}</strong><button type="button" onclick={() => void loadNotifications()}>{tr('Actualizar', 'Refresh')}</button></div>
						<div class="notification-list">
							{#if notices.length}
								{#each notices as notice (notice.id)}
									<button class:unread={!notice.read_at} class="notification-item" type="button" onclick={() => void openNotice(notice)}>
										<strong>{notice.title}</strong><span>{notice.message}</span><time>{new Date(notice.created_at).toLocaleString(localeState.current === 'en' ? 'en-US' : 'es', { dateStyle: 'short', timeStyle: 'short' })}</time>
									</button>
								{/each}
							{:else}<p class="notification-empty">{tr('Todavía no tienes notificaciones.', 'You have no notifications yet.')}</p>{/if}
						</div>
					</section>
				{/if}
			</div>
		{/if}
	</nav>
</header>

{#if toastMessage}<div class="site-toast" class:info={toastKind === 'info'} role="status" aria-live="polite">{toastMessage}</div>{/if}

<style>
	.site-header{position:sticky;top:0;z-index:50;box-sizing:border-box;display:flex;width:100%;height:76px;align-items:center;justify-content:space-between;padding:0 max(28px,calc((100vw - 1280px)/2));border-bottom:0;background:#ffffffed;backdrop-filter:blur(14px);box-shadow:none}
	.site-brand{display:flex;flex-shrink:0;align-items:center;gap:10px}.brand-image-link{display:flex;align-items:center}.brand-image-link img{display:block;width:52px;height:52px;object-fit:contain}
	.brand-copy{display:grid;gap:1px;text-decoration:none}.brand-word{font-family:'Skranji',cursive;font-size:35px;font-weight:400;line-height:.95;letter-spacing:0}.brand-black{color:#151515}.brand-red{color:#e03131}.brand-green{color:#14a800}.brand-copy small{margin-left:2px;color:#77847b;font-size:8px;font-weight:500;letter-spacing:.8px;line-height:1.2}
	.site-nav{display:flex;align-items:center;gap:clamp(14px,2vw,26px)}.site-nav>a{color:#34463a;font-size:12px;font-weight:500;text-decoration:none;white-space:nowrap}.site-nav>a:not(.publish-link){position:relative;border-radius:8px;padding:10px 11px}.site-nav>a:not(.publish-link):hover{background:#f2f8f0;color:#14a800}
	.personal-projects-link .crown{position:absolute;top:-3px;left:8%;transform:translate(-50%) rotate(344deg);border-radius:4px;background:#f2f8f0;padding:1px 3px;color:#d9a82e;font-size:17px;line-height:1;text-shadow:0 1px 0 #fff}
	.publish-link{display:inline-flex;min-height:44px;align-items:center;justify-content:center;gap:12px;border-radius:999px;background:#14a800;padding:0 19px;box-shadow:0 4px 12px #14a80020;color:white!important;font-size:12px;font-weight:600}.publish-link:hover{background:#108d00}.publish-link b{font-size:15px}
	.points-pill{border:1px solid #d6ead1;border-radius:999px;background:#f1f9ef;padding:9px 13px;color:#247e1b;font-size:10px;font-weight:700;white-space:nowrap}
	.signout{min-height:42px;border:1px solid #e1e9e2;border-radius:999px;background:#f7faf7;padding:0 15px;color:#405448;font-size:11px;white-space:nowrap;cursor:pointer}
	.user-name{max-width:150px;overflow:hidden;color:#34463a;font-size:11px;font-weight:600;text-overflow:ellipsis;white-space:nowrap}
	.notification-wrap{position:relative}.notification-button{position:relative;display:grid;width:40px;height:40px;place-items:center;border:1px solid #e1e9e2;border-radius:50%;background:white;color:#435448;font-size:20px;cursor:pointer}.notification-button:hover{background:#f2f8f0;color:#16850e}.notification-button i{position:absolute;top:-3px;right:-4px;display:grid;min-width:17px;height:17px;place-items:center;border:2px solid white;border-radius:99px;background:#e34b45;padding:0 3px;color:white;font-size:9px;font-style:normal}
	.notification-panel{position:absolute;top:calc(100% + 13px);right:-5px;z-index:60;width:min(360px,calc(100vw - 30px));overflow:hidden;border:1px solid #e2e9e3;border-radius:13px;background:white;box-shadow:0 16px 40px #173b2926}.notification-panel-heading{display:flex;align-items:center;justify-content:space-between;border-bottom:1px solid #edf1ed;padding:14px 16px;color:#23372a;font-size:13px}.notification-panel-heading button{border:0;background:none;color:#16850e;font-size:10px;font-weight:600;cursor:pointer}.notification-list{max-height:360px;overflow:auto}.notification-empty{margin:0;padding:24px 16px;color:#748178;font-size:11px;text-align:center}.notification-item{display:grid;width:100%;gap:5px;border:0;border-bottom:1px solid #f0f3f0;background:white;padding:13px 16px;text-align:left;cursor:pointer}.notification-item:hover,.notification-item.unread{background:#f5faf3}.notification-item strong{color:#25382b;font-size:11px}.notification-item span{color:#66756a;font-size:10px;line-height:1.5}.notification-item time{color:#909a92;font-size:9px}
	.site-toast{position:fixed;right:24px;bottom:24px;z-index:1000;max-width:min(420px,calc(100vw - 32px));border:1px solid #cbe6c4;border-radius:12px;background:#f2f8f0;padding:14px 18px;color:#245d20;font-size:13px;font-weight:600;box-shadow:0 10px 32px #173b2926;animation:toast-in .2s ease-out}.site-toast.info{border-color:#d9e5ef;background:#f3f8fc;color:#365b78}
	@keyframes toast-in{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:translateY(0)}}
	@media(max-width:820px){.site-header{padding:0 18px}.site-nav{gap:10px}.publish-link{padding-right:14px;padding-left:14px}}
	@media(max-width:720px){.site-header{height:68px;padding:0 15px}.site-brand{gap:7px}.brand-image-link img{width:43px;height:43px}.brand-word{font-size:30px}.brand-copy small{font-size:7px}.site-nav{gap:5px}.site-nav>a:not(.publish-link){display:none}.publish-link{min-height:40px;padding:0 12px;font-size:10px}.points-pill{padding:8px 10px;font-size:9px}.user-name{max-width:78px;font-size:9px}.signout{min-height:38px;padding:0 10px;font-size:9px}.notification-button{width:35px;height:35px;font-size:18px}.notification-panel{right:-10px}.site-toast{right:16px;bottom:16px}}
	.site-nav>a.active:not(.publish-link){display:inline-flex;background:#eaf6e7;color:#12850a;font-weight:700}.publish-link.active{outline:3px solid #bfe3b8;outline-offset:2px}.locale-switch{display:flex;align-items:center;gap:3px;color:#849087;font-size:10px}.locale-switch button{border:0;border-radius:5px;background:transparent;padding:5px 4px;color:#66746a;font-size:10px;font-weight:600;cursor:pointer}.locale-switch button.chosen{background:#edf7ea;color:#16850e;font-weight:800}
</style>
