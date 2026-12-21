import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import {FullscreenPanelReveal} from './panelReveal.js';

const SETTLE_DELAY_MS = 150;

export default class FullscreenWorkspaceExtension extends Extension {
    enable() {
        this._origins = new Map();
        this._pending = new Map();
        this._pendingNewWindows = new Map();
        this._signalIds = [];
        this._mutterSettings = new Gio.Settings({schema_id: 'org.gnome.mutter'});

        this._signalIds.push(global.window_manager.connect('size-change',
            (_wm, actor, change) => {
                if (change === Meta.SizeChange.FULLSCREEN)
                    this._queue(actor?.meta_window, true);
                else if (change === Meta.SizeChange.UNFULLSCREEN)
                    this._queue(actor?.meta_window, false);
            }));

        this._signalIds.push(global.window_manager.connect('map',
            (_wm, actor) => this._queueNewWindow(actor?.meta_window)));

        this._signalIds.push(global.window_manager.connect('destroy',
            (_wm, actor) => this._onDestroy(actor?.meta_window)));

        this._panelReveal = new FullscreenPanelReveal();
        this._panelReveal.enable();
    }

    disable() {
        this._panelReveal?.disable();
        this._panelReveal = null;

        for (const id of this._signalIds)
            global.window_manager.disconnect(id);
        this._signalIds = [];

        for (const id of this._pending.values())
            GLib.source_remove(id);
        this._pending.clear();
        for (const id of this._pendingNewWindows.values())
            GLib.source_remove(id);
        this._pendingNewWindows.clear();
        this._origins.clear();
        this._mutterSettings = null;
    }

    _queue(window, enteringFullscreen) {
        if (!this._canManage(window))
            return;

        if (enteringFullscreen)
            this._cancelPendingNewWindow(window);
        this._cancelPending(window);

        const id = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_DELAY_MS, () => {
            this._pending.delete(window);

            try {
                // The window may have been destroyed while the timer was pending.
                if (!window.get_compositor_private())
                    return GLib.SOURCE_REMOVE;

                if (enteringFullscreen && window.is_fullscreen())
                    this._isolate(window);
                else if (!enteringFullscreen && !window.is_fullscreen())
                    this._restore(window);
            } catch (error) {
                console.warn(`Fullscreen Workspace: ${error}`);
            }

            return GLib.SOURCE_REMOVE;
        });

        this._pending.set(window, id);
    }

    _canManage(window) {
        if (!window ||
            window.window_type !== Meta.WindowType.NORMAL ||
            window.is_always_on_all_workspaces() ||
            window.get_transient_for())
            return false;

        const primaryOnly = this._mutterSettings.get_boolean('workspaces-only-on-primary');
        return !primaryOnly ||
            window.get_monitor() === window.get_display().get_primary_monitor();
    }

    _queueNewWindow(window) {
        if (!this._canManage(window))
            return;

        this._cancelPendingNewWindow(window);
        const id = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_DELAY_MS, () => {
            this._pendingNewWindows.delete(window);

            try {
                if (!window.get_compositor_private() || window.is_fullscreen())
                    return GLib.SOURCE_REMOVE;

                this._redirectNewWindow(window);
            } catch (error) {
                console.warn(`Fullscreen Workspace: ${error}`);
            }

            return GLib.SOURCE_REMOVE;
        });
        this._pendingNewWindows.set(window, id);
    }

    _redirectNewWindow(window) {
        const current = window.get_workspace();
        if (!current)
            return;

        const monitor = window.get_monitor();
        const fullscreenWindow = current.list_windows().find(candidate =>
            candidate !== window &&
            candidate.is_fullscreen() &&
            candidate.get_monitor() === monitor);
        if (!fullscreenWindow)
            return;

        const target = this._findNonFullscreenWorkspace(fullscreenWindow, current);
        if (!target || target === current)
            return;

        window.change_workspace(target);
        target.activate_with_focus(window, global.get_current_time());
    }

    _findNonFullscreenWorkspace(fullscreenWindow, current) {
        const monitor = fullscreenWindow.get_monitor();
        const origin = this._origins.get(fullscreenWindow);

        // The workspace the fullscreen window came from is the most natural
        // place for applications launched while it occupies its own workspace.
        if (origin &&
            this._workspaceExists(origin.workspace) &&
            !this._hasFullscreenWindows(origin.workspace, monitor))
            return origin.workspace;

        const manager = global.workspace_manager;
        const originIndex = origin?.index ?? current.index();
        let nearest = null;
        let nearestDistance = Infinity;

        for (let i = 0; i < manager.get_n_workspaces(); i++) {
            const workspace = manager.get_workspace_by_index(i);
            if (workspace === current || this._hasFullscreenWindows(workspace, monitor))
                continue;

            const distance = Math.abs(i - originIndex);
            if (distance < nearestDistance) {
                nearest = workspace;
                nearestDistance = distance;
            }
        }

        return nearest ?? manager.append_new_workspace(false, global.get_current_time());
    }

    _hasFullscreenWindows(workspace, monitor) {
        return workspace.list_windows().some(window =>
            window.is_fullscreen() && window.get_monitor() === monitor);
    }

    _isolate(window) {
        if (this._origins.has(window))
            return;

        const source = window.get_workspace();
        if (!source)
            return;

        const target = this._findEmptyWorkspace(source, window.get_monitor());
        if (!target || target === source)
            return;

        this._origins.set(window, {
            workspace: source,
            index: source.index(),
            monitor: window.get_monitor(),
        });

        window.change_workspace(target);
        target.activate_with_focus(window, global.get_current_time());
    }

    _restore(window) {
        const origin = this._origins.get(window);
        if (!origin)
            return;

        this._origins.delete(window);

        let target = this._workspaceExists(origin.workspace) ? origin.workspace : null;
        target ??= this._nearestOccupiedWorkspace(
            origin.index,
            origin.monitor,
            window.get_workspace());

        // If the original workspace had no other windows, GNOME may have removed
        // it. With nowhere meaningful to return to, staying here is least disruptive.
        if (!target || target === window.get_workspace())
            return;

        window.change_workspace(target);
        target.activate_with_focus(window, global.get_current_time());
    }

    _findEmptyWorkspace(source, monitor) {
        const manager = global.workspace_manager;

        // Search backwards so GNOME's trailing dynamic workspace is preferred.
        for (let i = manager.get_n_workspaces() - 1; i >= 0; i--) {
            const workspace = manager.get_workspace_by_index(i);
            if (workspace !== source && !this._hasAppWindows(workspace, monitor))
                return workspace;
        }

        // Fixed workspace layouts may not have an empty workspace available.
        return manager.append_new_workspace(false, global.get_current_time());
    }

    _hasAppWindows(workspace, monitor) {
        return workspace.list_windows().some(window =>
            window.window_type === Meta.WindowType.NORMAL &&
            !window.is_always_on_all_workspaces() &&
            window.get_monitor() === monitor);
    }

    _workspaceExists(workspace) {
        if (!workspace)
            return false;

        const manager = global.workspace_manager;
        for (let i = 0; i < manager.get_n_workspaces(); i++) {
            if (manager.get_workspace_by_index(i) === workspace)
                return true;
        }
        return false;
    }

    _nearestOccupiedWorkspace(originIndex, monitor, excludedWorkspace) {
        const manager = global.workspace_manager;
        let nearest = null;
        let nearestDistance = Infinity;

        for (let i = 0; i < manager.get_n_workspaces(); i++) {
            const workspace = manager.get_workspace_by_index(i);
            if (workspace === excludedWorkspace ||
                !this._hasAppWindows(workspace, monitor))
                continue;

            const distance = Math.abs(i - originIndex);
            if (distance < nearestDistance) {
                nearest = workspace;
                nearestDistance = distance;
            }
        }

        return nearest;
    }

    _cancelPending(window) {
        const id = this._pending.get(window);
        if (id) {
            GLib.source_remove(id);
            this._pending.delete(window);
        }
    }

    _cancelPendingNewWindow(window) {
        const id = this._pendingNewWindows.get(window);
        if (id) {
            GLib.source_remove(id);
            this._pendingNewWindows.delete(window);
        }
    }

    _onDestroy(window) {
        if (!window)
            return;

        this._cancelPending(window);
        this._cancelPendingNewWindow(window);
        this._origins.delete(window);
    }
}
