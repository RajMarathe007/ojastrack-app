package com.ojastrack.app

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin

/**
 * A quick-panel tile drawn from the state the app saves for its widgets
 * ([OjasState]). It draws itself each time the panel opens, and again while
 * the panel is open whenever the app saves a new state, such as after one of
 * its own taps has been carried out in the background.
 *
 * On a locked phone the tiles show their names only, and a tap asks for the
 * phone to be unlocked first.
 */
abstract class OjasTile : TileService() {
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == OjasState.STATE_KEY) {
            saved()
            draw()
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        HomeWidgetPlugin.getData(this).registerOnSharedPreferenceChangeListener(listener)
        draw()
    }

    override fun onStopListening() {
        HomeWidgetPlugin.getData(this).unregisterOnSharedPreferenceChangeListener(listener)
        closed()
        super.onStopListening()
    }

    /** The app saved a new state: what was shown ahead of it can go. */
    protected open fun saved() {}

    /** The panel closed. */
    protected open fun closed() {}

    protected abstract fun draw()

    /** On the lock screen of a phone with a PIN, pattern or password. */
    protected val onLockScreen get() = isLocked && isSecure

    protected fun whenUnlocked(run: () -> Unit) {
        if (isLocked) unlockAndRun { run() } else run()
    }

    /** Opens the app, doing [action] at once (see [OjasState.link]), and closes the panel. */
    @SuppressLint("StartActivityAndCollapseDeprecated")
    protected fun openApp(action: String? = null) = whenUnlocked {
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(OjasState.open(this, action))
        } else {
            val intent = Intent(this, MainActivity::class.java)
                .setAction(HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION)
                .setData(OjasState.link(action))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            // Android 13 and older: the intent itself.
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    /** Sends a background tap; false if Android dropped it. */
    protected fun send(tap: PendingIntent): Boolean = try {
        tap.send()
        true
    } catch (e: PendingIntent.CanceledException) {
        false
    }

    protected fun show(label: String, subtitle: String?, state: Int, icon: Int) {
        val tile = qsTile ?: return
        tile.label = label
        if (Build.VERSION.SDK_INT >= 29) tile.subtitle = subtitle
        tile.contentDescription = if (subtitle == null) label else "$label, $subtitle"
        tile.state = state
        tile.icon = Icon.createWithResource(this, icon)
        tile.updateTile()
    }
}

/** Water: adds your one-tap size without opening the app, and shows "1.2 of 3 L". */
class WaterTileService : OjasTile() {
    /** Added from this tile and not yet in a saved state. */
    private var addedMl = 0

    override fun saved() {
        addedMl = 0
    }

    override fun draw() {
        val s = OjasState(this)
        when {
            !s.ready -> show(getString(R.string.tile_water), "Open OjasTrack", Tile.STATE_INACTIVE, R.drawable.ic_quick_water)
            onLockScreen -> show(getString(R.string.tile_water), null, Tile.STATE_ACTIVE, R.drawable.ic_quick_water)
            else -> show(
                getString(R.string.tile_water),
                "${OjasState.litres(s.waterMl + addedMl)} of ${OjasState.litres(s.waterGoalMl)} L",
                Tile.STATE_ACTIVE,
                R.drawable.ic_quick_water,
            )
        }
    }

    override fun onClick() {
        super.onClick()
        if (!OjasState(this).ready) {
            openApp()
            return
        }
        whenUnlocked {
            val s = OjasState(this)
            if (send(OjasState.addWater(this, s.waterTapMl))) {
                addedMl += s.waterTapMl
                draw()
            }
        }
    }
}

/** Now: what's on now, ticked off with a tap; with nothing on, a tap opens Today. */
class NowTileService : OjasTile() {
    /** Ticked off from this tile and not yet in a saved state. */
    private val ticked = HashSet<String>()

    /** What was just ticked off, shown until the panel closes. */
    private var justDone: String? = null

    override fun saved() {
        ticked.clear()
    }

    override fun closed() {
        justDone = null
    }

    override fun draw() {
        val name = getString(R.string.tile_now)
        val s = OjasState(this)
        val done = justDone
        val current = s.current(ticked)
        when {
            done != null -> show("Done", if (onLockScreen) null else done, Tile.STATE_INACTIVE, R.drawable.ic_quick_check)
            s.items == null -> show(name, "Open OjasTrack", Tile.STATE_INACTIVE, R.drawable.ic_quick_check)
            onLockScreen -> show(
                name,
                null,
                if (current != null) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE,
                R.drawable.ic_quick_check,
            )
            current != null -> show(current.title, "Till ${s.time(current.end)}", Tile.STATE_ACTIVE, R.drawable.ic_quick_check)
            else -> {
                val next = s.next(ticked)
                show(
                    name,
                    if (next != null) "Next: ${next.title} at ${s.time(next.start)}" else "Nothing on now",
                    Tile.STATE_INACTIVE,
                    R.drawable.ic_quick_check,
                )
            }
        }
    }

    override fun onClick() {
        super.onClick()
        if (OjasState(this).current(ticked) == null) {
            openApp()
            return
        }
        whenUnlocked {
            val s = OjasState(this)
            val current = s.current(ticked) ?: return@whenUnlocked
            if (send(OjasState.done(this, current, s.today))) {
                ticked.add(current.id)
                justDone = current.title
                draw()
            }
        }
    }
}

/** Say it: opens OjasTrack listening; what you say goes in by itself, with Undo. */
class SayTileService : OjasTile() {
    override fun draw() {
        show(getString(R.string.tile_say), "Log by voice", Tile.STATE_ACTIVE, R.drawable.ic_quick_mic)
    }

    override fun onClick() {
        super.onClick()
        openApp("say")
    }
}
