'use strict';
'require fs';
'require uci';
'require dockerman.common as dm2';

/*
Copyright 2026
Docker manager JS for Luci by Paul Donald <newtwen+github@gmail.com>
Based on Docker Lua by lisaac <https://github.com/lisaac/luci-app-dockerman>
LICENSE: GPLv2.0

Local tweaks (Melieahs/openwrt-3215u):
- overview keeps only the summary info table + theme-aware stat cards
- raw "Version" / "Environment" dumps moved to the separate Info page (info.js)
- cards restyled with CSS variables so they follow the active LuCI theme (maofan)
*/

/**
 * Returns a Set of image IDs in use by containers
 * @param {Array} containers - Array of container objects
 * @returns {Set<string>} Set of image IDs
 */
function getImagesInUseByContainers(containers) {
	const inUse = new Set();
	for (const c of containers || []) {
		if (c.ImageID) inUse.add(c.ImageID);
		else if (c.Image) inUse.add(c.Image);
	}
	return inUse;
}

/**
 * Returns a Set of network IDs in use by containers
 * @param {Array} containers - Array of container objects
 * @returns {Set<string>} Set of network IDs
 */
function getNetworksInUseByContainers(containers) {
	const inUse = new Set();
	for (const c of containers || []) {
		const networks = c.NetworkSettings?.Networks;
		if (networks && typeof networks === 'object') {
			for (const netName in networks) {
				const net = networks[netName];
				if (net.NetworkID) inUse.add(net.NetworkID);
				else if (netName) inUse.add(netName);
			}
		}
	}
	return inUse;
}

/**
 * Returns a Set of volume names in use by containers
 * @param {Array} containers - Array of container objects
 * @returns {Set<string>} Set of volume names
 */
function getVolumesInUseByContainers(containers) {
	const inUse = new Set();
	for (const c of containers || []) {
		const mounts = c.Mounts;
		if (Array.isArray(mounts)) {
			for (const m of mounts) {
				if (m.Type === 'volume' && m.Name) inUse.add(m.Name);
			}
		}
	}
	return inUse;
}

const OVERVIEW_CSS = `
.dm-overview {
	--dm-card-bg: var(--mf-card, #ffffff);
	--dm-card-border: var(--mf-border, #dddddd);
	--dm-card-subtle: var(--mf-card-subtle, #f6f8fa);
	--dm-ink: var(--mf-ink, #333333);
	--dm-muted: var(--mf-muted, #666666);
	--dm-accent: var(--mf-accent, #0066cc);
	--dm-green: var(--mf-green, #28a745);
	--dm-shadow: var(--mf-shadow, 0 2px 10px rgba(15, 23, 42, 0.06));
}
.dm-overview .dm-cards {
	display: grid;
	grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
	gap: 14px;
	margin: 4px 0 20px;
}
.dm-overview a.dm-card {
	display: flex;
	align-items: center;
	gap: 14px;
	padding: 16px 18px;
	background: var(--dm-card-bg);
	border: 1px solid var(--dm-card-border);
	border-radius: 16px;
	box-shadow: var(--dm-shadow);
	color: var(--dm-ink);
	text-decoration: none;
	transition: border-color 0.15s ease, box-shadow 0.15s ease, transform 0.15s ease;
}
.dm-overview a.dm-card:hover {
	border-color: var(--dm-accent);
	box-shadow: 0 6px 18px rgba(0, 0, 0, 0.12);
	text-decoration: none;
	transform: translateY(-1px);
}
.dm-overview .dm-card-icon {
	flex: none;
	width: 54px;
	height: 54px;
	display: flex;
	align-items: center;
	justify-content: center;
	border-radius: 14px;
	background: var(--dm-card-subtle);
}
.dm-overview .dm-card-icon img {
	width: 34px;
	height: 34px;
	object-fit: contain;
	display: block;
}
html[data-darkmode="true"] .dm-overview .dm-card-icon.dm-icon-mono img {
	filter: invert(0.88) brightness(1.08);
}
html[data-darkmode="true"] .dm-overview .dm-card-icon.dm-icon-color img {
	filter: brightness(1.22) saturate(1.05);
}
.dm-overview .dm-card-body {
	flex: 1;
	min-width: 0;
}
.dm-overview .dm-card-title {
	font-size: 16px;
	font-weight: 700;
	line-height: 1.3;
	color: var(--dm-ink);
	margin-bottom: 6px;
}
.dm-overview .dm-card-stats {
	font-size: 13.5px;
	line-height: 1.65;
	color: var(--dm-muted);
}
.dm-overview .dm-card-stats b {
	font-weight: 700;
	color: var(--dm-accent);
	margin-left: 4px;
}
.dm-overview .dm-card-stats b.dm-ok {
	color: var(--dm-green);
}
`;

return dm2.dv.extend({
	load() {
		return Promise.all([
			dm2.docker_version(),
			dm2.docker_info(),
			dm2.container_list().then(r => r.body || []),
			dm2.image_list().then(r => r.body || []),
			dm2.network_list().then(r => r.body || []),
			dm2.volume_list().then(r => r.body || []),
			dm2.callMountPoints(),
		]);
	},

	handleAction(name, action, ev) {
		return dm2.callRcInit(name, action).then(function(ret) {
			if (ret)
				throw _('Command failed');

			return true;
		}).catch(function(e) {
			L.ui.addTimeLimitedNotification(null, E('p', _('Failed to execute "/etc/init.d/%s %s" action: %s').format(name, action, e)), 5000, 'warning');
		});
	},

	render([version_response,
			info_response,
			container_list,
			image_list,
			network_list,
			volume_list,
			mounts,
		]) {
		const docker_ep = uci.get('dockerd', 'globals', 'hosts');
		let isLocal = false;
		if (!docker_ep || docker_ep.length === 0 || docker_ep.map(e => e.includes('.sock')).filter(Boolean).length == 1)
			isLocal = true;

		if (info_response?.code !== 200) {
			return E('div', {}, [ info_response?.body?.message ]);
		}

		const view = this;
		const info = info_response.body;

		this.concount = info?.Containers || 0;
		this.conactivecount = info?.ContainersRunning || 0;

		/* Because the df function that reconciles Volumes, Networks and Containers
		is slow on large and busy dockerd endpoints, we do it here manually. It's fast. */
		this.imgcount = image_list.length;
		this.imgactivecount = getImagesInUseByContainers(container_list)?.size || 0;

		this.netcount = network_list.length;
		this.netactivecount = getNetworksInUseByContainers(container_list)?.size || 0;

		this.volcount = volume_list?.Volumes?.length;
		this.volactivecount = getVolumesInUseByContainers(container_list)?.size || 0;

		this.freespace = isLocal ? mounts.find(m => m.mount === info?.DockerRootDir)?.avail || 0 : 0;
		if (isLocal && this.freespace !== 0)
			this.freespace = '(' + '%1024.2m'.format(this.freespace) + ' ' + _('Available') + ')';

		const mainContainer = E('div', { 'class': 'cbi-map dm-overview' });
		mainContainer.appendChild(E('style', {}, OVERVIEW_CSS));

		// Add heading and description first
		mainContainer.appendChild(E('h2', { 'class': 'section-title' }, [_('Docker - Overview')]));
		mainContainer.appendChild(E('div', { 'class': 'cbi-map-descr' }, [
			_('An overview with the relevant data is displayed here with which the LuCI docker client is connected.'),
		]));

		if (isLocal)
			mainContainer.appendChild(E('div', { 'class': 'cbi-section' }, [
				E('div', { 'style': 'display: flex; gap: 5px; flex-wrap: wrap; margin-bottom: 10px;' }, [
					E('button', { 'class': 'btn cbi-button-action neutral', 'click': () => this.handleAction('dockerd', 'restart') }, _('Restart', 'daemon restart action')),
					E('button', { 'class': 'btn cbi-button-action negative', 'click': () => this.handleAction('dockerd', 'stop') }, _('Stop', 'daemon stop action')),
				])
			]));

		// Create the info table
		const summaryTable = new L.ui.Table(
			[_('Info'), ''],
			{ id: 'containers-table', style: 'width: 100%; table-layout: auto;' },
			[]
		);

		summaryTable.update([
			[ _('Docker Version'), version_response.body.Version ],
			[ _('Api Version'), version_response.body.ApiVersion ],
			[ _('CPUs'), info_response.body.NCPU ],
			[ _('Total Memory'), '%1024.2m'.format(info_response.body.MemTotal) ],
			[ _('Docker Root Dir'), `${info_response.body.DockerRootDir} ${ (isLocal && this.freespace) ? this.freespace : '' }` ],
			[ _('Index Server Address'), info_response.body.IndexServerAddress ],
			[ _('Registry Mirrors'), info_response.body.RegistryConfig?.Mirrors || '-' ],
		]);

		// Wrap the table in a cbi-section
		mainContainer.appendChild(E('div', { 'class': 'cbi-section' }, [
			summaryTable.render()
		]));

		// Status cards (theme-aware styling, see OVERVIEW_CSS)
		mainContainer.appendChild(E('div', { 'class': 'dm-cards' }, [
			this.overviewBadge(`${this.dockerman_url}/containers`, 'dockerman/containers.svg', 'color',
				_('Containers'),
				_('Total: '), view.concount,
				_('Running: '), view.conactivecount),
			this.overviewBadge(`${this.dockerman_url}/images`, 'dockerman/images.svg', 'mono',
				_('Images'),
				_('Total: '), view.imgcount,
				view.imgactivecount ? _('In Use: ') : '', view.imgactivecount || ''),
			this.overviewBadge(`${this.dockerman_url}/networks`, 'dockerman/networks.svg', 'mono',
				_('Networks'),
				_('Total: '), view.netcount,
				view.netactivecount ? _('In Use: ') : '', view.netactivecount || ''),
			this.overviewBadge(`${this.dockerman_url}/volumes`, 'dockerman/volumes.svg', 'mono',
				_('Volumes'),
				_('Total: '), view.volcount,
				view.volactivecount ? _('In Use: ') : '', view.volactivecount || ''),
		]));

		return mainContainer;
	},

	overviewBadge(url, icon, iconKind, caption, total_caption, total_count, active_caption, active_count) {
		return E('a', { 'class': 'dm-card', href: url, title: _('Go to relevant configuration page') }, [
			E('div', { 'class': 'dm-card-icon dm-icon-' + iconKind }, [
				E('img', { src: L.resource(icon), alt: '' })
			]),
			E('div', { 'class': 'dm-card-body' }, [
				E('div', { 'class': 'dm-card-title' }, caption),
				E('div', { 'class': 'dm-card-stats' }, [ total_caption, E('b', {}, total_count) ]),
				(active_caption || active_count)
					? E('div', { 'class': 'dm-card-stats' }, [ active_caption, E('b', { 'class': 'dm-ok' }, active_count) ])
					: ''
			])
		]);
	}
});
