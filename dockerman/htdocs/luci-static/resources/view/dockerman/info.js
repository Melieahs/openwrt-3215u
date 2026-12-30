'use strict';
'require form';
'require dockerman.common as dm2';

/*
Docker - Info: detailed Docker version / environment dump, moved off the
overview page (Melieahs/openwrt-3215u local tweak).
*/

return dm2.dv.extend({
	load() {
		return Promise.all([
			dm2.docker_version(),
			dm2.docker_info(),
		]);
	},

	render([version_response, info_response]) {
		if (info_response?.code !== 200)
			return E('div', {}, [ info_response?.body?.message ]);

		const version_headers = [];
		const version_body = [];
		const info_body = [];

		this.parseHeaders(version_response.headers, version_headers);
		this.parseBody(version_response.body, version_body);
		this.parseBody(info_response.body, info_body);

		const m = new form.JSONMap({
			vb: version_body,
			ib: info_body
		});
		m.readonly = true;
		m.tabbed = false;

		let s;

		// Version and Environment tables
		s = m.section(form.TableSection, 'vb', _('Version'));
		s.anonymous = true;
		s.option(form.DummyValue, 'entry', _('Name'));
		s.option(form.DummyValue, 'value', _('Value'));

		s = m.section(form.TableSection, 'ib', _('Environment'));
		s.anonymous = true;
		s.filterrow = true;
		s.option(form.DummyValue, 'entry', _('Entry'));
		s.option(form.DummyValue, 'value', _('Value'));

		return m.render()
			.then(fe => {
				return E('div', { 'class': 'cbi-map' }, [
					E('h2', { 'class': 'section-title' }, ['Docker - ', _('Info')]),
					fe
				]);
			});
	}
});
