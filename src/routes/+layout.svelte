<script lang="ts">
	import '../styles/global.css';
	import SiteHeader from '../lib/components/SiteHeader.svelte';

	let { children } = $props();
</script>

<SiteHeader />
{@render children()}
