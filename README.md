# Parity Check Tuning NG  

A fork, by chodeus, of Parity Check Tuning by Dave Walker (itimpi). See [what NG adds](#what-ng-adds), or [CHANGELOG.md](CHANGELOG.md) for every change. For a bug or a question, please [open an issue](https://github.com/chodeus/Parity-Check-Tuning-NG/issues/new/choose) here rather than posting in the Unraid forums.

To install it, paste this into **Plugins > Install Plugin**. If you have the original, install this over it: uninstalling the original first deletes its settings.

```
https://raw.githubusercontent.com/chodeus/Parity-Check-Tuning-NG/main/parity.check.tuning.plg
```

For the beta, which gets fixes and features first:

```
https://raw.githubusercontent.com/chodeus/Parity-Check-Tuning-NG/beta/parity.check.tuning.plg
```

Fine-tune the execution of long-running array operations such as Parity Checks, Parity-Sync/Data Rebuild, and Disk Clear so they are automatically run in increments at convenient times rather than having to run to completion uninterrupted.

This will be of particular use to those who have large parity drives which can mean a full scheduled parity check can take a day or more to complete.   By using this plugin the parity check can be run in smaller increments that are scheduled to run when the array would otherwise be idle.  

The plugin records extra information in the parity check history such as the number of increments; the total elapsed time; and the type of check that was run.  Notifications about array operations sent by the plugin will be more detailed than those that are built as standard into unRaid.

The plugin also allows for such operations to be automatically paused (and later resumed) if disk temperatures exceed specified thresholds (or alternatively for the server to be shutdown).

Starting with Unraid 6.9.0 it is also possible for array operations to be restarted after an array stop/start or a shutdown/reboot.  In addition a Parity Problems Assistant is introduced that allows for partial parity checks to be used to help with resolving parity check errors.
  
The plugin includes extensive help built into the GUI.  The help for individual settings can be accessed by clicking on the text of the setting or the Help icon <?> at the top right of the unRaid GUI can be used to toggle it all on/off.

## What NG adds

NG builds on Dave Walker's work: the idea and the design are his, and years of his development are behind it. It carries that on with:

- **One finish notification** with the time and average speed of the whole check, however many parts it ran in
- **More detail in notifications**: a pause or resume says why, and how many errors have been found so far
- **Temperature limits that follow Unraid**: Fahrenheit, separate limits for SSDs, and impossible readings are ignored
- **Shutdown options that work on their own**: one for a disk that gets too hot, one for when an operation has run to its end
- **Your own pauses are kept**: a check you paused by hand stays paused when mover or a backup ends
- **Increments for more setups**: weekly schedules, two parity disks, and the automatic check after an unclean shutdown
- **Restarts**: a check keeps its place even when the array takes minutes to stop or start
- **Cumulative parity check**: with this on in Unraid, the plugin leaves the pausing of checks to Unraid
- **Parity history** that leaves every pause out of the run time and speed, also one for heat or made with Unraid's own button
- **Settings checked as you save**: times that cannot work are refused, and you are told when they don't fit Unraid's schedule
- **Fuller translation**: the dialogs and day names on the settings page can be translated too

## Licence

GNU General Public License, version 2 only: see [LICENSE](LICENSE). The original plugin is copyright Dave Walker (itimpi); its history page is also copyright Lime Technology and Bergware International.
