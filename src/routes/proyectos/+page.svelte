<script lang="ts">
	import { onMount } from 'svelte';
	const itchProfile = 'https://slam.itch.io/';
	const steamSearch = 'https://store.steampowered.com/search/?developer=549gamestudio';
	type Game = { id: string; title: string; url: string; image: string; description: string; price: string; genre: string; platform: string; source: 'itch.io' | 'Steam' };
	const fallback: Game[] = [
		{ id:'5468024',title:'Sprout - Grow your goals. One quest at a time.',url:'https://slam.itch.io/sprout',image:'https://img.itch.zone/aW1nLzMyOTY0OTI4LnBuZw==/315x250%23c/GM1Yll.png',description:'Grow your goals. One quest at a time.',price:'',genre:'',platform:'Android',source:'itch.io' },
		{ id:'5418105',title:'Sonara',url:'https://slam.itch.io/sonara',image:'https://img.itch.zone/aW1nLzMyNjQwMDY5LnBuZw==/315x250%23c/OAQcQA.png',description:'',price:'$2.99',genre:'',platform:'Windows',source:'itch.io' },
		{ id:'5415603',title:'SafeRing — Call Control and Link Protection',url:'https://slam.itch.io/safering',image:'https://img.itch.zone/aW1nLzMyNjI0MDE0LnBuZw==/315x250%23c/E2Mb%2FR.png',description:'Protección para llamadas y enlaces.',price:'$1.99',genre:'',platform:'Android',source:'itch.io' },
		{ id:'4441443',title:'Ziphoric',url:'https://slam.itch.io/ziphoric',image:'https://img.itch.zone/aW1nLzI2NDgxMjAxLnBuZw==/315x250%23c/zpeZpY.png',description:'Connect numbered points in sequence, trace clever paths, and fill the grid without mistakes.',price:'$4.99',genre:'Puzzle',platform:'Windows',source:'itch.io' },
		{ id:'4431521',title:'The Network of Shadows',url:'https://slam.itch.io/shadows',image:'https://img.itch.zone/aW1nLzI2NDYxODE0LnBuZw==/315x250%23c/3YtS0f.png',description:'Hack. Decrypt. Find the mole. All from an old terminal.',price:'$4.99',genre:'Interactive Fiction',platform:'Windows',source:'itch.io' },
		{ id:'4410590',title:'PolyDefend',url:'https://slam.itch.io/polydefend',image:'https://img.itch.zone/aW1nLzI2Mzc3MTI4LnBuZw==/315x250%23c/0qRqqY.png',description:'Geometric tower defense where every wave deals you a different hand.',price:'$4.99',genre:'Strategy',platform:'Windows',source:'itch.io' },
		{ id:'4400917',title:'VisioRec - Lightweight Screen Recorder for Windows',url:'https://slam.itch.io/visiorec',image:'https://img.itch.zone/aW1nLzI2MjM2ODkzLnBuZw==/315x250%23c/lcGE%2B0.png',description:'Record your screen instantly — lightweight, fast, and no bloat.',price:'',genre:'',platform:'Windows',source:'itch.io' },
		{ id:'350884',title:'ProjectEhO',url:'https://slam.itch.io/project-sonar',image:'https://img.itch.zone/aW1nLzE3NDU4OTgucG5n/315x250%23c/WHV0CS.png',description:'',price:'',genre:'Survival',platform:'Windows',source:'itch.io' },
		{ id:'29379',title:'Box',url:'https://slam.itch.io/box',image:'https://img.itch.zone/aW1hZ2UvMjkzNzkvMTIyNTg2LnBuZw==/315x250%23c/O1v%2FxL.png',description:'Rápido rápido debes escapar de varios cuartos antes de que se termine el tiempo.',price:'',genre:'Puzzle',platform:'',source:'itch.io' },
	];
	let games = $state<Game[]>(fallback);
	let sourceAvailable = $state(false);
	function decode(value: string) {
		const el = document.createElement('textarea'); el.innerHTML = value.replace(/<[^>]*>/g, '');
		return el.value.trim();
	}
	onMount(() => {
		let active = true;
		void (async () => {
			try {
				const response = await fetch(itchProfile, { signal: AbortSignal.timeout(8000) });
				if (!response.ok) throw new Error('itch.io not available');
				const html = await response.text();
				const gridStart = html.indexOf('class="game_grid_widget base_widget user_game_grid"');
				const collectionsStart = html.indexOf('<section class="collections"');
				const chunk = gridStart >= 0 ? html.slice(gridStart, collectionsStart > gridStart ? collectionsStart : undefined) : '';
				const cells = [...chunk.matchAll(/<div data-game_id="(\d+)" class="game_cell[\s\S]*?(?=<div data-game_id="|$)/g)];
				const liveGames = cells.flatMap((match) => {
					const id = match[1], item = match[0];
					const link = item.match(/<a href="(https:\/\/slam\.itch\.io\/[^"]+)" class="title game_link"[^>]*>([\s\S]*?)<\/a>/);
					if (!link) return [];
					return [{ id, title: decode(link[2]), url: link[1], image: item.match(/data-lazy_src="([^"]+)"/)?.[1] ?? '', description: decode(item.match(/<div[^>]*class="game_text"[^>]*>([\s\S]*?)<\/div>/)?.[1] ?? ''), price: decode(item.match(/<div class="price_value">([\s\S]*?)<\/div>/)?.[1] ?? ''), genre: decode(item.match(/<div class="game_genre">([\s\S]*?)<\/div>/)?.[1] ?? ''), platform: decode(item.match(/<span class="web_flag">([\s\S]*?)<\/span>/)?.[1] ?? ''), source: 'itch.io' as const }];
				});
				if (active && liveGames.length) { games = liveGames; sourceAvailable = true; }
			} catch { if (active) sourceAvailable = false; }
		})();
		return () => { active = false; };
	});
</script>

<svelte:head><title>Proyectos personales — 549.GameStudio</title><meta name="description" content="Juegos, herramientas y experimentos creados por 549.GameStudio." /></svelte:head>
<main class="games-page"><section class="intro"><div class="eyebrow"><span></span>549.GAMESTUDIO · PROYECTOS PERSONALES</div><h1>Ideas que se convierten<br /><em>en proyectos.</em></h1><p>Juegos, herramientas y experimentos creados por 549.GameStudio.</p><a class="profile-link" href={itchProfile} target="_blank" rel="noopener noreferrer">Ver perfil en itch.io <span>↗</span></a><a class="steam-profile-link" href={steamSearch} target="_blank" rel="noopener noreferrer">Ver en Steam <span>↗</span></a></section>
	<section class="projects-section"><div class="section-heading"><div><div class="section-kicker">PORTAFOLIO</div><h2>Proyectos publicados</h2></div><span class="project-count">{games.length} {games.length === 1 ? 'proyecto' : 'proyectos'}</span></div>
		{#if sourceAvailable}<div class="game-grid">{#each games as game (game.id)}<a class="game-card" href={game.url} target="_blank" rel="noopener noreferrer"><div class="cover">{#if game.image}<img src={game.image} alt="" loading="lazy" />{:else}<div class="cover-placeholder">549<span>work</span></div>{/if}<span class="open-game">↗</span></div><div class="game-info"><div class="game-tags"><span class="game-tag platform">{game.source}</span>{#if game.genre}<span class="game-tag">{game.genre}</span>{/if}{#if game.platform}<span class="game-tag platform">{game.platform}</span>{/if}</div><h3>{game.title}</h3><p class="game-description">{game.description || 'Explora este proyecto de 549.GameStudio.'}</p><div class="game-footer"><span>{game.price || (game.source === 'Steam' ? 'Consultar precio' : 'Gratis')}</span><b>Ver proyecto →</b></div></div></a>{/each}</div>
		{:else}<div class="unavailable"><div class="unavailable-icon">↗</div><h3>Visita el portafolio en itch.io</h3><p>No pudimos cargar los proyectos ahora mismo. Puedes verlos directamente en el perfil oficial.</p><a class="profile-link" href={itchProfile} target="_blank" rel="noopener noreferrer">Abrir slam.itch.io ↗</a></div>{/if}
	</section><footer><span>© 549.GameStudio</span><a href={itchProfile} target="_blank" rel="noopener noreferrer">Perfil oficial en itch.io ↗</a></footer>
</main>
<style>
	.games-page{--green:#14a800;--ink:#1e3025;--muted:#6c7a70;--line:#e5ebe6;max-width:1160px;margin:auto;padding:0 24px 55px;color:var(--ink)}.intro{position:relative;overflow:hidden;margin:28px 0 32px;border:1px solid #dcebd8;border-radius:20px;background:radial-gradient(ellipse at 85% 10%,#dff2da 0,transparent 40%),linear-gradient(125deg,#f7fbf5,#fff 72%);padding:48px 52px}.eyebrow,.section-kicker{display:flex;align-items:center;gap:8px;color:#617269;font:10px 'DM Mono',monospace;letter-spacing:1px}.eyebrow span{width:7px;height:7px;border-radius:50%;background:var(--green)}h1{margin:19px 0 12px;color:#173b29;font-size:clamp(38px,5vw,58px);font-weight:600;line-height:1.04;letter-spacing:-2.5px}h1 em{color:var(--green);font-style:normal}.intro>p{margin:0 0 22px;color:var(--muted);font-size:14px;line-height:1.7}.profile-link{display:inline-flex;align-items:center;gap:12px;border:1px solid #14a800;border-radius:999px;background:#14a800;padding:12px 17px;color:white;font-size:12px;font-weight:700;text-decoration:none}.steam-profile-link{display:inline-flex;align-items:center;gap:8px;margin-left:8px;border:1px solid #dce3e9;border-radius:999px;padding:11px 16px;color:#34495b;font-size:12px;font-weight:700;text-decoration:none}.projects-section{padding:6px 0 30px}.section-heading{display:flex;align-items:end;justify-content:space-between;margin-bottom:17px}.section-kicker{font-size:9px}.section-heading h2{margin:7px 0 0;font-size:24px}.project-count{color:#758178;font:11px 'DM Mono',monospace}.game-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:16px}.game-card{min-width:0;display:flex;flex-direction:column;overflow:hidden;border:1px solid var(--line);border-radius:14px;background:#fff;color:inherit;text-decoration:none;transition:.18s}.game-card:hover{transform:translateY(-3px);border-color:#b8dcb2;box-shadow:0 12px 28px #173b2912}.cover{position:relative;aspect-ratio:1.5;background:#f1f5f1}.cover img{display:block;width:100%;height:100%;object-fit:cover}.open-game{position:absolute;right:11px;bottom:11px;display:grid;width:30px;height:30px;place-items:center;border-radius:50%;background:#12251ad9;color:white;font-size:16px}.cover-placeholder{display:grid;width:100%;height:100%;place-content:center;background:#eaf6e7;color:#173b29;font-size:32px;text-align:center}.cover-placeholder span{color:var(--green)}.game-info{display:flex;flex:1;flex-direction:column;padding:15px 16px 14px}.game-tags{display:flex;flex-wrap:wrap;gap:6px;min-height:22px}.game-tag{border-radius:99px;background:#eff8ed;padding:4px 8px;color:#21851a;font-size:9px;font-weight:600}.game-tag.platform{background:#f1f4f6;color:#536878}.game-info h3{min-height:43px;margin:10px 0 6px;font-size:16px;line-height:1.35}.game-description{display:-webkit-box;min-height:38px;margin:0;overflow:hidden;color:#718076;font-size:11px;line-height:1.6;-webkit-box-orient:vertical;line-clamp:2;-webkit-line-clamp:2}.game-footer{display:flex;justify-content:space-between;gap:10px;margin-top:auto;border-top:1px solid #edf1ed;padding-top:12px;color:#617067;font-size:10px}.game-footer b{color:#16850e}.unavailable{display:grid;justify-items:center;border:1px dashed #dce7dc;border-radius:14px;padding:48px 20px;text-align:center}.unavailable h3{margin:13px 0 6px;font-size:17px}.unavailable p{max-width:450px;color:var(--muted);font-size:12px;line-height:1.6}footer{display:flex;justify-content:space-between;border-top:1px solid var(--line);padding-top:18px;color:#859087;font-size:10px}footer a{color:#526b57;text-decoration:none}
	@media(max-width:900px){.game-grid{grid-template-columns:repeat(2,minmax(0,1fr))}}@media(max-width:600px){.games-page{padding:0 15px 38px}.intro{margin:19px 0 25px;padding:32px 23px}h1{font-size:39px;letter-spacing:-1.7px}.game-grid{grid-template-columns:1fr;gap:12px}.game-card{display:grid;grid-template-columns:38% minmax(0,1fr)}.cover{height:100%;min-height:150px;aspect-ratio:auto}.game-info{padding:12px}.game-info h3{font-size:14px}.steam-profile-link{margin:9px 0 0}footer{gap:12px;flex-wrap:wrap}}
</style>
