'use strict';
'require view';
'require form';
'require uci';

return view.extend({
	load: function() {
		return uci.load('ledoff');
	},

	render: function() {
		var m, s, o;

		m = new form.Map('ledoff', _('指示灯'),
			_('在这里，您可以开启/关闭所有指示灯。'));

		s = m.section(form.NamedSection, 'main', 'ledoff');
		s.addremove = false;
		s.anonymous = false;

		o = s.option(form.Flag, 'enabled', _('指示灯'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Flag, 'disable_led', _('定时关闭'));
		o.default = '0';
		o.rmempty = false;
		o.depends('enabled', '1');

		o = s.option(form.Value, 'start_time', _('开始时间'),
			_('定时关闭的开始时间（HH:MM）。'));
		o.default = '00:00';
		o.placeholder = '00:00';
		o.rmempty = false;
		o.depends({ 'enabled': '1', 'disable_led': '1' });
		o.validate = function(section_id, value) {
			if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(value || ''))
				return _('时间格式无效，请使用 HH:MM（如 00:00）');
			return true;
		};

		o = s.option(form.Value, 'end_time', _('结束时间'),
			_('定时关闭的结束时间（HH:MM）。开始时间与结束时间相同表示全天熄灭；结束时间早于开始时间表示跨夜，例如 22:00 到 07:00。'));
		o.default = '07:00';
		o.placeholder = '07:00';
		o.rmempty = false;
		o.depends({ 'enabled': '1', 'disable_led': '1' });
		o.validate = function(section_id, value) {
			if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(value || ''))
				return _('时间格式无效，请使用 HH:MM（如 07:00）');
			return true;
		};

		return m.render();
	}
});
