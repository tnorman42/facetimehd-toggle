import Atk from 'gi://Atk';
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';

const HELPER_PATH = '/usr/local/sbin/facetimehd-ctl';
const MODULE_SYSFS = '/sys/module/facetimehd';
const SYNC_INTERVAL_SEC = 5;
const HELPER_TIMEOUT_SEC = 10;
const PILL_CLASSES = ['facetimehd-pill-off', 'facetimehd-pill-on', 'facetimehd-pill-busy'];

function runHelperAsync(action, parentCancellable) {
    return new Promise((resolve) => {
        const callCancellable = new Gio.Cancellable();
        let timerId = 0;
        let parentCancelId = 0;
        let timedOut = false;

        const clearTimer = () => {
            if (timerId) {
                GLib.Source.remove(timerId);
                timerId = 0;
            }
        };

        const cleanup = () => {
            clearTimer();
            if (parentCancelId && parentCancellable) {
                parentCancellable.disconnect(parentCancelId);
                parentCancelId = 0;
            }
        };

        if (parentCancellable) {
            if (parentCancellable.is_cancelled()) {
                resolve({ok: false, stdout: '', stderr: 'Cancelled'});
                return;
            }
            parentCancelId = parentCancellable.connect(() => {
                clearTimer();
                callCancellable.cancel();
            });
        }

        try {
            const proc = Gio.Subprocess.new(
                ['sudo', '-n', HELPER_PATH, action],
                Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE
            );
            timerId = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, HELPER_TIMEOUT_SEC, () => {
                timerId = 0;
                timedOut = true;
                callCancellable.cancel();
                try {
                    proc.force_exit();
                } catch (_e) {
                    // Best-effort: setuid sudo cannot be killed by unprivileged GNOME Shell.
                }
                return GLib.SOURCE_REMOVE;
            });
            proc.communicate_utf8_async(null, callCancellable, (p, res) => {
                cleanup();
                try {
                    const [, stdout, stderr] = p.communicate_utf8_finish(res);
                    resolve({
                        ok: p.get_successful(),
                        stdout: (stdout ?? '').trim(),
                        stderr: (stderr ?? '').trim(),
                    });
                } catch (e) {
                    resolve({
                        ok: false,
                        stdout: '',
                        stderr: timedOut
                            ? `Timed out after ${HELPER_TIMEOUT_SEC}s waiting for ${HELPER_PATH}.`
                            : String(e),
                    });
                }
            });
        } catch (e) {
            cleanup();
            resolve({ok: false, stdout: '', stderr: String(e)});
        }
    });
}

const WebcamToggleButton = GObject.registerClass(
class WebcamToggleButton extends PanelMenu.Button {
    _init() {
        super._init(0.0, 'FaceTime HD Webcam Toggle', true);

        this.accessible_role = Atk.Role.TOGGLE_BUTTON;
        this._destroyed = false;
        this._busy = false;
        this._cancellable = new Gio.Cancellable();

        this._pill = new St.BoxLayout({
            style_class: 'facetimehd-pill facetimehd-pill-off',
            y_align: Clutter.ActorAlign.CENTER,
        });

        this._icon = new St.Icon({
            icon_name: 'camera-disabled-symbolic',
            style_class: 'facetimehd-icon',
            y_align: Clutter.ActorAlign.CENTER,
        });

        this._label = new St.Label({
            text: '',
            style_class: 'facetimehd-label',
            y_align: Clutter.ActorAlign.CENTER,
        });

        this._pill.add_child(this._icon);
        this._pill.add_child(this._label);
        this.add_child(this._pill);

        this.connect('button-press-event', (_actor, event) => {
            if (event.get_button() === Clutter.BUTTON_PRIMARY) {
                this._toggle().catch(console.error);
                return Clutter.EVENT_STOP;
            }
            return Clutter.EVENT_PROPAGATE;
        });

        this._syncState();

        // Zero-subprocess sysfs stat() check to stay in sync with external CLI changes
        this._timerId = GLib.timeout_add_seconds(
            GLib.PRIORITY_DEFAULT,
            SYNC_INTERVAL_SEC,
            () => {
                if (this._destroyed)
                    return GLib.SOURCE_REMOVE;
                if (!this._busy)
                    this._syncState();
                return GLib.SOURCE_CONTINUE;
            }
        );
    }

    vfunc_key_release_event(event) {
        const sym = event.get_key_symbol();
        if (sym === Clutter.KEY_space || sym === Clutter.KEY_Return || sym === Clutter.KEY_KP_Enter) {
            this._toggle().catch(console.error);
            return Clutter.EVENT_STOP;
        }
        return Clutter.EVENT_PROPAGATE;
    }

    _isLoaded() {
        return GLib.file_test(MODULE_SYSFS, GLib.FileTest.IS_DIR);
    }

    _setPillClass(cls) {
        for (const c of PILL_CLASSES)
            this._pill.remove_style_class_name(c);
        this._pill.add_style_class_name(cls);
    }

    _syncState() {
        if (this._destroyed)
            return;
        const on = this._isLoaded();
        if (on) {
            this._setPillClass('facetimehd-pill-on');
            this._icon.icon_name = 'camera-web-symbolic';
            this._label.text = 'Cam ON';
            this._label.visible = true;
            this.accessible_name = 'Webcam is ON — click to turn OFF';
        } else {
            this._setPillClass('facetimehd-pill-off');
            this._icon.icon_name = 'camera-disabled-symbolic';
            this._label.text = '';
            this._label.visible = false;
            this.accessible_name = 'Webcam is OFF — click to turn ON';
        }
    }

    async _toggle() {
        if (this._destroyed || this._busy)
            return;
        this._busy = true;

        const targetAction = this._isLoaded() ? 'off' : 'on';
        this._setPillClass('facetimehd-pill-busy');
        this._label.text = targetAction === 'on' ? 'Cam…' : 'Off…';
        this._label.visible = true;

        let res = {ok: false, stdout: '', stderr: ''};
        try {
            res = await runHelperAsync(targetAction, this._cancellable);
        } finally {
            this._busy = false;
        }
        if (this._destroyed)
            return;

        this._syncState();

        if (!res.ok) {
            Main.notifyError(
                'Webcam Toggle Failed',
                res.stderr || `Could not switch webcam ${targetAction}.`
            );
        }
    }

    _onDestroy() {
        this._destroyed = true;
        if (this._timerId) {
            GLib.Source.remove(this._timerId);
            this._timerId = 0;
        }
        if (this._cancellable) {
            this._cancellable.cancel();
            this._cancellable = null;
        }
        super._onDestroy();
    }
});

export default class WebcamToggleExtension extends Extension {
    enable() {
        this._indicator = new WebcamToggleButton();
        Main.panel.addToStatusArea(this.uuid, this._indicator, 1, 'right');
    }

    disable() {
        if (this._indicator) {
            this._indicator.destroy();
            this._indicator = null;
        }
    }
}
