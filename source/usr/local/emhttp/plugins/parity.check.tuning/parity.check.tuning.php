#!/usr/bin/php
<?PHP
/*
 * Script parity,check.tuning.php that is run to carry out support taskssendNotification( for the parity.check.tuning plugin.
 *
 * It can be triggered in a variety of ways such as an Unraid event; a cron job;
 * a page file command; or from another script.
 *
 * It takes a parameter describing the action required.
 *
 * In can also be called via CLI as the command 'parity.check' to expose functionality
 * that relates to parity checking.
 *
 * Copyright 2019-2026, Dave Walker (itimpi).
 * Changed since December 2026 by chodeus for Parity Check Tuning NG: https://github.com/chodeus/Parity-Check-Tuning-NG
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License version 2,
 * as published by the Free Software Foundation.
 *
 * Limetech is given explicit permission to use thfis code in any way they like.
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * Useful site for checking php sytax: https://phphub.net/linter/
 */

if (PHP_SAPI != 'cli') exit;	// not for the web server, which would run it when its address is opened

require_once '/usr/local/emhttp/plugins/parity.check.tuning/parity.check.tuning.helpers.php';

// Work out what type of action triggered calling this script
if (empty($argv)) {
  parityTuningLoggerDebug(_("ERROR") . ": " . _("No action specified"));
  exit(0);
}

$command = (count($argv) > 1) ? trim($argv[1]) : '?';
spacerDebugLine(true, $command);

// Normally cron triggers actions on minute boundaries and this can lead to two different
// invocations of this script running in parallel.  Adding a random delay to the monitor 
// tasks which are not time critical is an attempt to stop simultaneous calls interleaving
// although if they do things should still operate OK, but the logs look a lot tidier 
// and are easier to interpret.

$parityTuningCLI = isset($argv)?(basename($argv[0]) == 'parity.check'):false;
if (!$parityTuningCLI) {
	$sleepTime = rand(5,10);
	parityTuningLoggerTesting (sprintf('waiting %d seconds to minimnise chance of race conditions', $sleepTime));
	sleep ($sleepTime);		// Desynchonize calls via cron
	loadVars();					// Allow for fact these might have changed while sleeping.
}

// Show the start of the action in the logs requested via the command line argument(s)
// Effectively each command line option is like an event type1

if ($parityTuningCLI) parityTuningLoggerTesting("CLI Mode active");

// Some useful constants local to this file
// Marker files are used to try and inicate state type information
define('UNRAID_PARITY_SYNC_FILE',      '/boot/config/forcesync');		        // Presence of file used by Unraid to detect unclean Shutdown (we currently ignore)
define('UNRAID_PARITY_HISTORY_FILE',   '/boot/config/parity-checks.log');		// File that holds history of array operations  
define('PARITY_TUNING_CRON_FILE',      PARITY_TUNING_FILE_PREFIX . 'cron');	    // File created to hold current cron settings for this plugin
define('PARITY_TUNING_PROGRESS_FILE',  PARITY_TUNING_FILE_PREFIX . 'progress'); // Created when array operation active to hold increment info
define('PARITY_TUNING_PROGRESS_SAVE',  PARITY_TUNING_FILE_PREFIX . 'progress.save');// Created when analysis completed
define('PARITY_TUNING_INCREMENT_FILE',  PARITY_TUNING_FILE_PREFIX . 'increment');// Present when within increment times
define('PARITY_TUNING_MOVER_FILE',     PARITY_TUNING_FILE_PREFIX . 'mover');	 // Present once mover has been seen running during an array operation
define('PARITY_TUNING_BACKUP_FILE',    PARITY_TUNING_FILE_PREFIX . 'backup');	// Present once a backup has been seen running during an array operation
define('PARITY_TUNING_WAITING_FILE',   PARITY_TUNING_FILE_PREFIX . 'waiting');	// Present when mover or a backup is why the array operation is paused
define('PARITY_TUNING_CUMULATIVE_FILE', PARITY_TUNING_FILE_PREFIX . 'cumulative');	// Present once the user is told that Unraid makes the increments
define('PARITY_TUNING_HOT_FILE',       PARITY_TUNING_FILE_PREFIX . 'hot');	    // Present when paused because at least one drive found to have reached 'hot' temperature
define('PARITY_TUNING_CRITICAL_FILE',  PARITY_TUNING_FILE_PREFIX . 'critical'); // Created when parused besause at least one drive found to reach critical temperature
define('PARITY_TUNING_DISKS_FILE',     PARITY_TUNING_FILE_PREFIX . 'disks');    // Copy of disks.ini  info saved to allow check if disk configuration changed
define('PARITY_TUNING_TIDY_FILE',      PARITY_TUNING_FILE_PREFIX . 'tidy');	    // Create when we think there was a tidy shutdown
define('PARITY_TUNING_SHUTDOWN_FILE',  PARITY_TUNING_FILE_PREFIX . 'shutdown');	// Create when shutdown required after array operation
define('PARITY_TUNING_STARTING_FILE',  PARITY_TUNING_FILE_PREFIX . 'starting');	// Create when array start is initiated
define('PARITY_TUNING_STOPPING_FILE',  PARITY_TUNING_FILE_PREFIX . 'stopping');	// Create when array stop is initiated
define('PARITY_TUNING_SPINUP_FILE',    'ParityTuningSpinup');					// Create when we think drive needs spinning up
define('PARITY_TUNING_HISTORY_FILE',    PARITY_TUNING_FILE_PREFIX . 'history');


// This plugin will never do anything if array is not started
// TODO Check if Maintenance mode has a different value for the state

// if (($var['mdState'] != 'STARTED' & (! $command == 'updatecron')) {
//     parityTuningLoggerTesting ('mdState=' . $var['mdState']);
//     parityTuningLoggerTesting(_('Array not started so no action taken'));
//     exit(0);
// }


// check for presence of any plugin marker files that can
// (optionally) exist on flash drive indicating status (useful 
// to know when testing the plugin

$filesToCheck = array(UNRAID_PARITY_SYNC_FILE,
   					  PARITY_TUNING_TIDY_FILE,
					  PARITY_TUNING_PROGRESS_FILE,
//					  PARITY_TUNING_PROGRESS_SAVE,
					  PARITY_TUNING_AUTOMATIC_FILE,
					  PARITY_TUNING_MANUAL_FILE,
					  PARITY_TUNING_SCHEDULED_FILE,
					  PARITY_TUNING_INCREMENT_FILE,
					  PARITY_TUNING_RESTART_FILE,
		  			  PARITY_TUNING_BACKUP_FILE,
					  PARITY_TUNING_PARTIAL_FILE, 	
					  PARITY_TUNING_DISKS_FILE,
					  PARITY_TUNING_HOT_FILE,
					  PARITY_TUNING_CRITICAL_FILE,
					  PARITY_TUNING_STARTING_FILE,
					  PARITY_TUNING_STOPPING_FILE,
					  PARITY_TUNING_SHUTDOWN_FILE, 
					  PARITY_TUNING_MOVER_FILE,
					  PARITY_TUNING_WAITING_FILE,
					  PARITY_TUNING_CUMULATIVE_FILE);
foreach ($filesToCheck as $filename) {
	if ($parityTuningCfg['parityTuningLogging'] > 1) {
		// For effeciency only do these checks in Testing logging mode
		if (file_exists($filename)) {
			$tidyname=str_replace(PARITY_TUNING_FILE_PREFIX,'',$filename);
			parityTuningLoggerTesting("$tidyname marker file present");
		}
	}
}


switch (strtolower($command)) {

	//--------------------------------- PHP triggered ----------------------------
	//						Options triggered by PHP of shell scripts
	
	case 'config':
		parityTuningLogger (sprintf( _('Versions: Unraid %s, Plugin %s'),$parityTuningUnraidVersion,substr($parityTuningVersion,0,-1)));
		parityTuningLogger(_('Configuration'));
		parityTuningLogger(print_r($parityTuningCfg,true));
		// FALLTHRU
	case 'updatecron':
		// set up cron entries based on current configuration values
		if (!updateCronEntries()) {
			sendNotification(_('Pause and Resume times not valid'), _('Array operations will not be paused at set times until this is corrected in the settings'), 'warning');
		}
        break;

    case 'mdcmd':
        // This case is aimed at telling when a scheduled call to
		// 'mdcmd' was made so that we can detect if a parity check
		// was started on a schedule or whether it was manually
		// started.
        $cmd = 'mdcmd '; for ($i = 3; $i < count($argv) ; $i++)  $cmd .= $argv[$i] . ' ';
        parityTuningLoggerDebug(sprintf(_('detected that mdcmd had been called from %s with command %s'), $argv[2], $cmd));
        switch (strtolower($argv[2])) {
			case 'crond':
			case 'sh':
			case 'bash':
				switch (strtolower($argv[3])) {
					case 'check':
						loadVars(5);         // give time for start/resume
						if (strtolower($argv[4] ?? '') === 'resume') {	// a correcting schedule gives no option
							parityTuningLoggerDebug ('... ' . _('Resume') . ' ' . $parityTuningDescription);
							parityTuningProgressWrite('RESUME');		// We want state after resume has started
						} else {
							if (file_exists(PARITY_TUNING_PROGRESS_FILE)) {
								parityTuningLoggerTesting('analyze previous progress before starting new one');
								parityTuningProgressAnalyze();
							}
							// Work out what type of trigger
							if (strtolower($argv[2]) === 'crond') {
								parityTuningLoggerTesting ('... ' . _('appears to be a regular scheduled check'));
								createMarkerFile(PARITY_TUNING_SCHEDULED_FILE);
								parityTuningProgressWrite ('SCHEDULED');
							} else {
								$triggerType = operationTriggerType();
								parityTuningLoggerTesting ("... appears to be a $triggerType array operation");
								parityTuningProgressWrite ($triggerType);
							}
						}
						break;
					case 'nocheck':
						loadVars(5);         // give time for pause/cancel
						// Unraid only gets a cancel after this, so its result is recorded later: by the cancel command below or the monitor
						if (strtolower($argv[4] ?? '') === 'pause') {
							parityTuningLoggerDebug ('...' . _('Pause') . ' ' . $parityTuningDescription);
							parityTuningProgressWrite ("PAUSE");
						}
						updateCronEntries();
						suppressMonitorNotification();
						break;
					}  // end of 'crond/sh' 
					break;
				
			// Not sure this can occur?	
			case 'array_started':
					if (($argv[4] ?? '') === 'pause') {
						parityTuningProgressWrite ('PAUSE');
					}
					break;
					
			// Not sure this can occur?						
			case 'started':
					updateCronEntries();
					parityTuningLoggerTesting('Must be part of restart operation so nothing further to do!');
					break;
					
					
			case 'mover':
					parityTuningLoggerTesting('... ignore as generated by mover');
					break; 	
					
			default:
					parityTuningLoggerDebug(_('Option not currently recognized').': '.$argv[2]);
					break;
		}  // end of operation type switch
		break;

	//-------------------------------- cron options ------------------------------
	//				Options set up to be run via cron at specified intervals
	
    case 'monitor':
        // This is invoked at regular intervals to try and detect
		// some sort of relevant status change that we need to take
		// some action on.  In particular disks overheating 
		// (or cooling back down).
        //
        // This is also the place where we can detect manual checks
		// have been started.
        //
        // The monitor frequency varies according to whether
		// temperatures are being checked or partial parity checks
		// are active as then we do it more often.

		if (! file_exists(PARITY_TUNING_EMHTTP_DISKS_FILE)) {
			parityTuningLoggerTesting('System appears to still be initializing - disk information not available');
			break;
		}	
		if (!$parityTuningStarted) {
			parityTuningLoggerTesting('Array not yet started so nothing to monitor');
			break;
		}
		reportCumulative();
		// See if array operation is being restarted
		// Apply some consistency checks here as well for safety reasons
		if (file_exists(PARITY_TUNING_RESTART_FILE)) {
			if (file_exists(PARITY_TUNING_PROGRESS_FILE)) {
				if ($parityTuningActive) {
					parityTuningLoggerTesting (_('no action taken as appears restart outstanding'));
				} else if (file_exists(PARITY_TUNING_STARTING_FILE) || file_exists(PARITY_TUNING_STOPPING_FILE)) {
					// Its services and disks can take many minutes
					parityTuningLoggerTesting ('restart is still to come as the array is starting or stopping');
				} else {
					loadVars(30);
					if (!$parityTuningActive) {
						parityTuningLoggerTesting (_('Restart requested - but appears to not be happening'));
						parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);	// Tidy up
					}
				}
				break;
			} else {
				// This condition should never happen if things are working as expected
				parityTuningLogger (_('Inconsistent state information - Restart requested but no progress file'));
				loadVars(30);			// Just in case STARTING is still running
				parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);	// Tidy up
			}
		}

		// Merges the limits set for single drives into $disks
		require_once "$docroot/webGui/include/CustomMerge.php";
		$display = $dynamixCfg['display'];
		// Unraid ignores a reading above 120 as well
		$misread = [];
		foreach ($disks as $name => $drive) if ((float)($drive['temp'] ?? 0) > 120) {
			$disks[$name]['temp'] = '*';
			$misread[] = $name;
		}

		if ($parityTuningCfg['parityTuningHeatShutdown'] && ($criticalDrives = criticalDrives($disks, $display))) {
			$drives = listDrives($criticalDrives);
			file_put_contents (PARITY_TUNING_CRITICAL_FILE, "$drives\n");
			$msg = sprintf('%s: ', _('Following drives overheated')) . $drives;
			parityTuningDeleteFile(PARITY_TUNING_SHUTDOWN_FILE);	// or a check that has just finished asks for a second one
			if (isArrayOperationActive()) $msg .= '<br>' . $parityTuningDescription . parityTuningCompleted();
			powerOff(_('Array being shutdown due to drive overheating'), $msg);
			break;
		}

		// Handle monitoring of partial checks (a cancelled one is only tidied up, further down)

		if (parityTuningPartial() && (isArrayOperationActive() || $var['sbSyncExit'] != -4)) {
			// The range it was started with: the page saves a new one before the plugin can refuse it
			$parityTuningCfg = array_replace($parityTuningCfg, @parse_ini_file(PARITY_TUNING_PARTIAL_FILE) ?: []);
			if (isArrayOperationActive()) {
				$parityTuningSector = $parityTuningPos * 2;
				if ($parityTuningSector < $parityTuningCfg['parityProblemEndSector']) {
					parityTuningLoggerTesting ("Partial check: sector reached:$parityTuningSector, end sector:".$parityTuningCfg['parityProblemEndSector']);
					break;
				}
				parityTuningLoggerTesting('Stop partial check');

				parityTuningProgressWrite('PARTIAL STOP');
				parityTuningProgressSave();					// Helps with debugging
				parityTuningDeleteFile (PARITY_TUNING_PROGRESS_FILE);
				exec('mdcmd nocheck');
				loadVars(3);			// Need to confirm this is long enough!
			}
			suppressMonitorNotification();
			$runType = ($parityTuningCfg['parityProblemCorrect'] == 0) ? _('Non-Correcting') : _('Correcting');
			sendNotification(_('Completed partial check') . " ($runType)",
			parityTuningPartialRange() . ' ' . _('Errors') . ' ' . $var['sbSyncErrs'] );
			parityTuningDeleteFile (PARITY_TUNING_PARTIAL_FILE);
			updateCronEntries();
			break;
		}

		$waitForTask = backGroundTaskRunning();

		// See if no array operation in progress so that we no longer need to consider pause/resume
		if (!isArrayOperationActive()) {
			parityTuningLoggerTesting (_('no array operation in progress'));
			parityTuningProgressAnalyze();
			parityTuningInactiveCleanup();
			break;
		}

		// Consistency checks
		$trigger = operationTriggerType();
		if (! is_readable(PARITY_TUNING_PROGRESS_FILE)) {
			parityTuningLoggerTesting (_('appears there is a running array operation but no Progress file yet created'));
			parityTuningLogger ($parityTuningDescription.' '._('detected'));
			parityTuningProgressWrite ($trigger);
		}
		// One that Unraid's schedule started has its progress file already, but not the more frequent monitor
		if (monitorInterval() != $parityTuningCfg['parityTuningMonitorBusy']) updateCronEntries();
		// Unraid's own buttons do not go through mdcmd, so a pause or resume with them is only seen here
		if (pauseNotRecorded()) loadVars(5);	// Another run of this plugin can be in the middle of it
		if ($parityTuningActive && pauseNotRecorded()) {
			parityTuningProgressWrite($parityTuningPaused?'PAUSE (MANUAL)':'RESUME (MANUAL)');
			parityTuningLogger($parityTuningDescription.': '.($parityTuningPaused?_('Manually paused'):_('Manually resumed')));
		}

		// Added Shutdown marker file if required
		if ($parityTuningCfg['parityTuningShutdown'] ) {
			if (! file_exists(PARITY_TUNING_SHUTDOWN_FILE)) {
				$msg=_('Server will be shutdown when array operation completes');
				parityTuningLogger ($msg);
				sendNotificationWithCompletion($msg);
				createMarkerFile (PARITY_TUNING_SHUTDOWN_FILE);
			}
		}

        // Check for disk temperature changes we are monitoring

        if (!$parityTuningCfg['parityTuningHeat'] && !file_exists(PARITY_TUNING_HOT_FILE)) {
            parityTuningLoggerTesting (_('Temperature monitoring switched off'));
            break;
        }

        // Get disk temperature information
		//
		// It is slightly complicated by the fact that the
		// temperature of spundown disks cannot be read.
		// We also need to allow for fact that indivdual disks
		// can override the global settings

        $hotDrives = array();       // drives that exceed pause threshold
        $warmDrives = array();      // drives that are between pause and resume thresholds
        $coolDrives = array();      // drives that are cooler than resume threshold
		$spinDrives = array();  	// drives that ase spundown so need spinning up to read temperatures
		$idleDrives = array();		// drives no longes being used
        $driveCount = 0;
        $arrayCount = 0;
        $status = '';
        parityTuningLoggerTesting (_('plugin temperature settings') 
									. ': ' . _('Pause') . ' ' .  $parityTuningCfg['parityTuningHeatHigh'] 
									. ', ' . _('Resume') . ' ' . $parityTuningCfg['parityTuningHeatLow']);
		// gather temperature information from all drives
        foreach ($disks as $drive) {
            $name=$drive['name'];
            $temp = $drive['temp'];
			// remove any lingering spinup marker file
			parityTuningDeleteFile ("/mnt/$name/".PARITY_TUNING_SPINUP_FILE);
			// The flash drive is ignored
			// All other drives are potentially checked even if not part of the array
            // if ((!startsWith($drive['status'],'DISK_NP')) && (!$name =='flash')) {
			if ((!startsWith($drive['status'],'DISK_NP')) && (!($name === 'flash'))) {
                $driveCount++;
				// Restrict it to checking array drives for other over-heating
				// TODO: Revisit whether restricting it to array drives is desireable or whether
				//		 opool drives overheating during a parity check can also pause a check.
				//		 This could also need looking at when multiple array support available
				//		 Would be nice to also include Unassigned Drives if possible
				if (isArrayDrive($name)) {
					$arrayCount++;
					list($driveWarning) = driveLimits($drive, $display);
					$hot  = $driveWarning - tempMargin('parityTuningHeatHigh');
					$cool = $driveWarning - tempMargin('parityTuningHeatLow');
					if ($temp == "*" ) { 	// spun down
						if ($driveWarning != 0 && in_array($name, $misread) && pausedForHeatOf($name)) {
							$warmDrives[$name] = $temp;
							$status = _('warm');
						} elseif ($drive['size'] > $parityTuningPos) {
							$spinDrives[] = $name;
						} else {
							$idleDrives[$name] = $temp;
							$status = _('past size');
						}
					} else {
						if ($driveWarning == 0) {
							$status = _('disabled');
						} else {
							if ($temp >= $hot) {		// first: a resume margin below the pause one makes a hot disk cool as well
							  $hotDrives[$name] = $temp;
							  $status = _('hot');
							} elseif ($temp <= $cool) {
							  $coolDrives[$name] = $temp;
							  $status = _('cool');
							} else {
								$warmDrives[$name] = $temp;
								$status = _('warm');
							}
						}
					}
					parityTuningLoggerTesting (sprintf('%s temp=%s%s, status=%s (drive settings: hot=%s%s, cool=%s%s',$name,
												($temp=='*')?'*':tempInDisplayUnit($temp),
												($temp=='*')?'':$parityTuningTempUnit, $status,
												tempInDisplayUnit($hot), $parityTuningTempUnit,
												tempInDisplayUnit($cool), $parityTuningTempUnit) . ')');
				}
			}
        }  // end of for loop gathering temperature information


		// Handle drives being paused/resumed due to temperature

        parityTuningLoggerDebug (sprintf('%s=%d, %s=%d, %s=%d, %s=%d, %s=%d, %s=%d', _('array drives'), $arrayCount, _('hot'), count($hotDrives), _('warm'), count($warmDrives), _('cool'), count($coolDrives),_('spundown'),count($spinDrives),_('idle'),count($idleDrives)));
        if (!$parityTuningPaused) {
			parityTuningDeleteFile(PARITY_TUNING_HOT_FILE);		// resumed by hand since, so a later pause is not for heat
			// PAUSE?
        	// Check if we need to pause because at least one drive too hot
            if (count($hotDrives) == 0) {
                parityTuningLoggerDebug (sprintf('%s',_('All array drives below temperature threshold for a Pause')));
            } else if ($parityTuningCfg['parityTuningHeat']) {
                $drives = listDrives($hotDrives);
                file_put_contents (PARITY_TUNING_HOT_FILE, "$drives\n");
                $msg = (sprintf('%s: ',_('Following drives overheated')) . $drives);
                parityTuningLogger (sprintf('%s %s %s: %s',_('Paused'), $parityTuningDescription, parityTuningCompleted(), $msg ));
                parityTuningProgressWrite('PAUSE (HOT)');
                exec('/usr/local/sbin/mdcmd "nocheck" "PAUSE"');
                sendTempNotification(opWithErrorCount(_('Pause')),$msg);
            }
        } else {
			// RESUME?
        	// Check if we need to resume because drives cooled sufficiently. 
            if (! file_exists(PARITY_TUNING_HOT_FILE)) {
				// No resume if temperature marker file not found
                parityTuningLoggerDebug (_('Array operation paused but not for temperature related reason'));
				break;
            } else {
             	if (count($hotDrives) != 0) {
					// No resume if hot drives still present
             		parityTuningLoggerDebug (_('Array operation paused with some drives still too hot to resume'));
					break;
                } else {
             		if (count($warmDrives) != 0) {
						// No resume if drives not sufficiently cooled
						parityTuningLoggerDebug (_('Array operation paused but drives not cooled enough to resume'));
						// Generate notification if Pause seemes to be excessive
						// (this may be due to resume threshold being too high)
						$waitMinutes = (int)((time() - filemtime(PARITY_TUNING_HOT_FILE)) / 60);
						$tooLongMinutes = $parityTuningCfg['parityTuningHeatTooLong'];
						if (($waitMinutes > $tooLongMinutes)
						&&  ($waitMinutes <= ($tooLongMinutes + $parityTuningCfg['parityTuningMonitorHeat'])))
						{
							sendTempNotification(opWithErrorCount(_('Waiting')), sprintf(_('Drives have been above resume temperature threshold for %s minutes'),$waitMinutes));
						}
						break;

					} else {
						if ($waitForTask) {
							parityTuningLoggerDebug (_('Array operation paused with drives cooled down, but mover or a backup is running'));
							break;
						}
						parityTuningLoggerTesting ('Some drives spun down - assume they are cool');
					//
					// Code below was an attempt to let the plugin spin up the drives to check temperature.
                    // Appears to not work for some unknown reason so lets simply resume the check array
					// operation assuming this will trigger Unraid to spin up drives.  WÂ¬we can then pause 
					// it again on next monitor point if any drives still hot.
					//
					//	if (count($spinDrives) != 0) {
					//		parityTuningLoggerDebug (_('Need to check temperatures of spundown drives'));
					//		foreach ($spinDrives as $spin) {
					//			parityTuningLoggerDebug(_('Spinning up').' '.$spin);
					//			$filename = '/mnt/$spin/'.PARITY_TUNING_SPINUP_FILE;
					//			parityTuningDeleteFile ($filename);
					//			file_put_contents ($filename, date(PARITY_TUNING_DATE_FORMAT, LOCK_EX));
					//			sleep(2);
					//		}
					//		break;
					//	}
						parityTuningDeleteFile (PARITY_TUNING_HOT_FILE);
						// Decide if we are outside an increment window
						// so must not resume even though drives cooled
						if (! isActivePeriod()) {
							parityTuningLogger(_('Outside times for increments so not resuming'));
							break;
						}
						parityTuningLogger (sprintf ('%s %s %s %s',_('Resumed'),$parityTuningDescription, parityTuningCompleted(), _('Drives cooled down')));
						sendTempNotification(opWithErrorCount(_('Resume')), _('Drives cooled down'));
						parityTuningProgressWrite('RESUME (COOL)');
						parityTuningResume(false);
                	}
				}
			}
        }
        break;

	case 'waitforend':	// Started by the plugin itself
		waitForEnd();
		break;

    // A resume of an array operation has been requested.
	// This could be via a scheduled cron task or a CLI command
		
    case 'resume':
		createMarkerFile(PARITY_TUNING_INCREMENT_FILE);
        parityTuningLoggerDebug (_('Resume request'));
		if (!$parityTuningStarted) {
			parityTuningLoggerCLI(_('Array not yet started so nothing to resume'), PARITY_TUNING_LOGGING_TESTING);
			break;
		}

		if (file_exists(PARITY_TUNING_RESTART_FILE)) {
			parityTuningLoggerCLI(_('Resume ignored as a restart is pending'), PARITY_TUNING_LOGGING_TESTING);
			break;
		}
        if (! isArrayOperationActive()) {
        	parityTuningLoggerCLI(_('Resume ignored as no array operation is in progress'), PARITY_TUNING_LOGGING_DEBUG);
			parityTuningInactiveCleanup();			// tidy up any marker files
        	break;
        }
		if (parityTuningPartial()) {
			parityTuningLoggerCLI(_('Resume ignored as a partial check is in progress'), PARITY_TUNING_LOGGING_DEBUG);
			break;
		}
		if (!$parityTuningPaused) {
			parityTuningLoggerCLI($parityTuningDescription . ' ' . _('already running'), PARITY_TUNING_LOGGING_DEBUG);
			break;
		}
		if (file_exists(PARITY_TUNING_HOT_FILE)) {
			parityTuningLoggerCLI(_('Resume ignored as the disks are too hot'), PARITY_TUNING_LOGGING_DEBUG);
			break;
		}
		if (backGroundTaskRunning()) {
			if ($parityTuningCLI || configuredAction()) {
				createMarkerFile(PARITY_TUNING_WAITING_FILE);
				parityTuningLoggerCLI(_('Resume waits until mover or the backup has ended'), PARITY_TUNING_LOGGING_DEBUG);
			}
			break;
		}

		// Handle special cases where pause had been because of mover running or disks
		// overheating and we are now outside the window for a scheduled resume
		if (!isActivePeriod()) {
			parityTuningLoggerTesting('resume but not inside increments time window for operation so ignored');
			parityTuningDeleteFile(PARITY_TUNING_HOT_FILE);
			parityTuningDeleteFile(PARITY_TUNING_MOVER_FILE);
			parityTuningDeleteFile(PARITY_TUNING_BACKUP_FILE);
		}				
		// The check for background tasks can have resumed it already
		if ($parityTuningPaused && ($parityTuningCLI || configuredAction())) {
			parityTuningResume($parityTuningCfg['parityTuningNotify']);
		}
		if ($parityTuningCLI) goto CLI_Status;
        break;

    // A pause of an array operation has been requested.
	// This could be via a scheduled cron task or a CLI command
	
    case 'pause':
	    parityTuningLoggerDebug (_('Pause request'));
		parityTuningDeleteFile(PARITY_TUNING_INCREMENT_FILE);
		if (!$parityTuningStarted) {
			parityTuningLoggerCLI(_('Array not yet started so nothing to pause'), PARITY_TUNING_LOGGING_TESTING);
			break;
		}
		if (file_exists(PARITY_TUNING_RESTART_FILE)) {
			parityTuningLoggerCLI(_('Pause ignored as a restart is pending'), PARITY_TUNING_LOGGING_TESTING);
			break;
		}
        if (! isArrayOperationActive()) {
            parityTuningLoggerCLI(_('Pause ignored as no array operation is in progress'), PARITY_TUNING_LOGGING_DEBUG);
            break;
		} else {
			parityTuningLoggerTesting('Continue Pause as array operation active');
        }
		if (parityTuningPartial()) {
			parityTuningLoggerCLI(_('Pause ignored as a partial check is in progress'), PARITY_TUNING_LOGGING_DEBUG);
			break;
		}
		// From here on it is paused by request, so the end of mover or a backup must not resume it
		if ($parityTuningCLI || configuredAction()) parityTuningDeleteFile(PARITY_TUNING_WAITING_FILE);
		// Nor must cooler disks. At the end of an increment they matter still: the next one waits for them
		if ($parityTuningCLI) parityTuningDeleteFile(PARITY_TUNING_HOT_FILE);

		// We only need to really issue the pause if not already paused
		if ($parityTuningPaused) {
			parityTuningLoggerCLI($parityTuningDescription . ' ' . _('already paused'), PARITY_TUNING_LOGGING_DEBUG);
			break;
		}

		if ($parityTuningCLI || configuredAction()) {
			// Remove any files indicated we might have paused for some other reason
			parityTuningDeleteFile(PARITY_TUNING_MOVER_FILE);
			parityTuningDeleteFile(PARITY_TUNING_BACKUP_FILE);
			parityTuningDeleteFile(PARITY_TUNING_HOT_FILE);
			parityTuningPause(actionDescription($parityTuningAction),$parityTuningCfg['parityTuningNotify']);
		}
		if ($parityTuningCLI) goto CLI_Status;
        break;	

	// Set up partial array parity checks for Parity Problems Assistant mode
	
    case 'partial':
		// The page can be older than a check that was started meanwhile, which the end sector would then stop
		$obstacle = parityTuningPartialObstacle() ?: parityTuningPartialRangeFault();
		if ($obstacle) {
			sendNotification(_('Partial check not started'), $obstacle, 'warning');
			break;
		}
		$range = '';
		foreach ($parityTuningCfg as $key => $value) {
			if (strpos($key, 'parityProblem') === 0) $range .= "$key=\"$value\"\n";
		}
		if (file_put_contents(PARITY_TUNING_PARTIAL_FILE, $range, LOCK_EX) !== strlen($range)) {
			parityTuningDeleteFile(PARITY_TUNING_PARTIAL_FILE);
			sendNotification(_('Partial check not started'), _('Its range could not be saved'), 'alert');
			break;
		}
		// TODO:  Consider accepting parameters to specify start and end (sector and/or %)
		parityTuningLoggerTesting('sectors '
				.$parityTuningCfg['parityProblemStartSector']
				.'-'
				.$parityTuningCfg['parityProblemEndSector']
				.', correct '
				.$parityTuningCfg['parityProblemCorrect']);
		updateCronEntries();
		$startSector = $parityTuningCfg['parityProblemStartSector'];
		$startSector -= ($startSector % 8);				// start Sector numbers must be multiples of 8
		$cmd = "mdcmd check " . ($parityTuningCfg['parityProblemCorrect'] == 0 ? 'no' : '') . "correct " . $startSector;
		parityTuningLoggerTesting("cmd:$cmd");
		exec ($cmd);
		loadVars(5);
		suppressMonitorNotification();
		parityTuningProgressWrite('PARTIAL');
		$runType = ($parityTuningCfg['parityProblemCorrect'] == 0) ? _('Non-Correcting') : _('Correcting');
		sendNotification(_('Partial parity check') . " ($runType)", parityTuningPartialRange());
		break;

	//	------------------------------ Unraid Events --------------------------------------
	//							Options that are triggered by Unraid events


	case 'starting':		// Button to start the array has been used (or auto-start)
		parityTuningLoggerDebug (_('Array is being started'));
		createMarkerFile(PARITY_TUNING_STARTING_FILE);
    	suppressMonitorNotification();
		
		// consistency check
		if (! file_exists(UNRAID_PARITY_SYNC_FILE)) {
			createMarkerFile(PARITY_TUNING_TIDY_FILE);
		} else {
			// Not sure this condition can actually arise but lets play safe 
			if (file_exists(PARITY_TUNING_TIDY_FILE)) {
				parityTuningLoggerDebug('plugin and Unraid disagree on whether unclean shutdown');
				parityTuningDeleteFile (PARITY_TUNING_TIDY_FILE);
			}
			parityTuningLogger(_('Unclean shutdown detected'));
			sendNotification(_('Unclean shutdown detected') , (file_exists(PARITY_TUNING_STOPPING_FILE)? _('Unable to stop array'): _('System crashed')),'alert'); 
			// Remove any state files that applied before the Unclean shutdown.
			parityTuningDeleteFile(PARITY_TUNING_MANUAL_FILE);
			parityTuningDeleteFile(PARITY_TUNING_SCHEDULED_FILE);
		}
		break;


	// runs with 'md' devices valid and when array is about to be started
	// Other services dependent on array active are not yet started
	
    case 'array_started':
    	if (file_exists(PARITY_TUNING_CRITICAL_FILE) && ($drives=file_get_contents(PARITY_TUNING_CRITICAL_FILE))) {
			$reason = _('Detected shutdown that was due to following drives reaching critical temperature');
			parityTuningLogger ("$reason\n$drives");
			sendNotification($reason, $drives, 'warning');
		}
		parityTuningDeleteFile(PARITY_TUNING_CRITICAL_FILE);
		// Its pause may have been missed while the server was off
		if ($parityTuningCfg['parityTuningFrequency'] != 1) parityTuningDeleteFile(PARITY_TUNING_INCREMENT_FILE);

		if (file_exists(PARITY_TUNING_HOT_FILE) && $drives=file_get_contents(PARITY_TUNING_HOT_FILE)) {
			$reason = _('Detected that array had been paused due to following drives getting hot');
			parityTuningLogger ("$reason\n$drives");
			touch(PARITY_TUNING_HOT_FILE);		// The time with the server off does not count
	    }
    	if (!file_exists(PARITY_TUNING_TIDY_FILE)) {
    		parityTuningLoggerTesting("Tidy shutdown file not present in $command event");
			suppressMonitorNotification();
			if (file_exists(PARITY_TUNING_PROGRESS_FILE)) {
				if (file_exists(PARITY_TUNING_RESTART_FILE)) {
					sendNotification (_('Array operation will not be restarted'), _('Unclean shutdown detected'), 'warning');
					parityTuningProgressWrite('RESTART CANCELLED');
					parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);
				}
			}
			parityTuningProgressWrite('ABORTED');
			parityTuningProgressSave();
			parityTuningInactiveCleanup();
			createMarkerFile(PARITY_TUNING_AUTOMATIC_FILE);	// Expect automatic check 
    	} 
    	break;

	// runs with when system startup complete and array is fully started
	
	case 'started':
        parityTuningLoggerDebug (_('Array has just been started'));
		suppressMonitorNotification();
		parityTuningDeleteFile(PARITY_TUNING_STARTING_FILE);
		parityTuningDeleteFile(PARITY_TUNING_STOPPING_FILE);

		// Sanity Checks on restart that mean restart will not be possible if they fail
		// (not sure these are all really necessary - but better safe than sorry!)
		if (file_exists(PARITY_TUNING_PROGRESS_FILE)) {
			if (! file_exists(PARITY_TUNING_DISKS_FILE)) {
				parityTuningLogger(_('Something wrong: progress information present without disks file present'));
				goto end_started;
			}
        } else if (file_exists(PARITY_TUNING_RESTART_FILE)) {
			parityTuningLogger(_('Something wrong: restart information present without progress present'));
		    goto end_started;
		}

		if (! file_exists(PARITY_TUNING_RESTART_FILE)) {
			parityTuningLogger (_('No restart information present'));
			goto end_started;
		}
	
		// Get restart information

		$restart = parse_ini_file(PARITY_TUNING_RESTART_FILE);
		parityTuningLoggerTesting('restart information:');
		foreach ($restart as $key => $value) parityTuningLoggerTesting("$key=$value");	
		$restartPos = $restart['mdResyncPos'];
		$restartPos += $restartPos;				// convert from 1K units to 512-byte sectors
		$restartCorrect = $restart['mdResyncCorr'];
		$restartAction= $restart['mdResyncAction'];
		$adj = $restartPos % 8;					// Position must be mutiple of 8
		$restartDescription = actionDescription($restartAction, $restartCorrect);	
		$restartPaused = ($restart['mdResync'] == 0);
		parityTuningLoggerTesting("restartPos: $restartPos, adjustment: $adj, paused: $restartPaused");
		if ($adj != 0) {			// Not sure this can occur but better to play safe
			$restartPos -= $adj;
		}
		$stop = stoppingRecord();
		// The same run can go on to its end while the array is still stopping
		if ($var['sbSyncExit'] == 0 && $var['sbSynced'] == $stop['sbSynced'] && $var['sbSynced2'] != $stop['sbSynced2']) {
			parityTuningLogger("$restartDescription " . _('had finished before the array stopped'));
			parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);
			parityTuningDeleteFile(PARITY_TUNING_SHUTDOWN_FILE);	// The array is in use again
			goto end_norestart;
		}
		if (disksChanged()) {
			$msg = _('Detected a change to the disk configuration');
			parityTuningLogger ($msg);
			sendNotification ($restartDescription . ' ' . _('will not be restarted'), $msg, 'alert');
			goto end_norestart;
		}

        // Handle restarting array operations

		parityTuningLogger('restart to be attempted');
		// If the operation was paused by then, it can be listed with the time of that
		$stopTime = $stop['sbSynced2'] > $stop['sbSynced'] ? $stop['sbSynced2'] : $stop['time'];
		// Special case for restarting operations that are not parity checks and where Unraid
		// automatically starte the array operation again from the beginning so we need to cancel
		// it before restarting it at the offset previously reached.
		loadVars(5);
		if ($parityTuningActive) {
			parityTuningLogger(_('Cancel automatically started array operation') 
								.' ('.$parityTuningAction
								. _('to get ready for restart').')');
			exec ('mdcmd nocheck');
			while ($parityTuningActive) loadVars(5);	// Wait while cancel is carried out
			parityTuningLoggerTesting('cancel completed');
		} else {
			parityTuningLoggerTesting('no array operation currently active');
		}
		// set up restart command
		$cmd = 'mdcmd check ' . ($restartCorrect ? '' : 'NO') . 'CORRECT ' . $restartPos;
		suppressMonitorNotification();
		parityTuningLoggerTesting('restart command: ' . $cmd);
		exec ($cmd);
		waitForOperation(true);
		// Unraid can add cancelled entries for the array stop and for the cancel above until the operation runs
		if ($parityTuningActive) removeHistoryCancelEntries($stopTime);
		// notification now array operation running
		suppressMonitorNotification();
		parityTuningProgressWrite('RESUME (RESTART)');
		$actionDescription =  $restartDescription . parityTuningCompleted();
		sendNotification(_('Array operation restarted'),  $actionDescription, 'normal');
		updateCronEntries();		// Make sure cron entries reflect operation in progress.
		
		if ($restartPaused) {
			parityTuningLogger(_('operation was paused when reboot initiated so pause it immediately'));
			parityTuningPause($restartDescription,$parityTuningCfg['parityTuningNotify']);
		}
		touch(PARITY_TUNING_PROGRESS_FILE, $stopTime);	// isUnraidPeriod() needs to know when it last ran
		if ($restartPaused) goto end_started;
		// NOTE:  Monitor process can pause it later as well if conditions for that are met.
		if (!isIncrementActive($restartAction)) {
			parityTuningLogger(_('Outside time slot for running operation type'));
			parityTuningPause(_('outside increment window'),$parityTuningCfg['parityTuningNotify']);
		}
		goto end_started;

end_norestart:
  		if (file_exists(PARITY_TUNING_RESTART_FILE)) {
			// This means we got here without attempting restart
  			parityTuningLogger(_('Restart will not be attempted'));
 			parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);
 			if (file_exists(PARITY_TUNING_PROGRESS_FILE)) {
 			    parityTuningProgressWrite('RESTART CANCELLED');
				parityTuningProgressWrite('ABORTED');
				parityTuningProgressSave();		// Unraid can be rebuilding a new disk already, which has its own records
 			}
 		}
 		parityTuningDeleteFile(PARITY_TUNING_DISKS_FILE);
        parityTuningDeleteFile(PARITY_TUNING_SCHEDULED_FILE);
		parityTuningDeleteFile(PARITY_TUNING_MANUAL_FILE);
		parityTuningDeleteFile(PARITY_TUNING_AUTOMATIC_FILE);
end_started:
		parityTuningProgressAnalyze();
		if (file_exists(PARITY_TUNING_TIDY_FILE)) {
			parityTuningLoggerTesting(_("does not appear to be an unclean shutdown"));
			parityTuningDeleteFile(PARITY_TUNING_TIDY_FILE);
		} else {
			// Unclean shutdown processing
			parityTuningLoggerTesting(_("appears to be an unclean shutdown"));
			parityTuningInactiveCleanup();
			if ($parityTuningNoParity) {
				parityTuningLoggerTesting(_("No parity present, so no automatic parity check"));
			} else {	
				loadVars(30);				// give time for any array operation to start
				if (!isArrayOperationActive()) {
					parityTuningLoggerTesting("array operation not actually Started by Unraid");
				} else {
					parityTuningLoggerTesting("array operation started by Unraid ($parityTuningAction)");
					if (! startsWith($parityTuningAction, 'check')) {
						parityTuningLoggerTesting("Not automatic check ($parityTuningAction)");
					} else {
						parityTuningLoggerTesting("array operation appears to be automatic check");
						createMarkerFile (PARITY_TUNING_AUTOMATIC_FILE);
						if (! isset($restartDescription)) $restartDescription = _('Parity-Check');
//						sendNotification (sprintf('%s %s %s',
//										_('Automatic Unraid'), 
//										$restartDescription, 
//										('started')), 
//										_('Unclean shutdown detected'), 
//										'warning');
//						suppressMonitorNotification();	
						if (splitByUnraid($parityTuningAction) || ! $parityTuningCfg['parityTuningAutomatic']) {
							parityTuningLoggerTesting(_('Automatic parity check pause not configured'));
						} else {
							parityTuningLoggerTesting(_('Pausing Automatic parity check configured'));
							if (isActivePeriod()) {
								parityTuningLoggerTesting('... ' . _('but in active period so leave running'));
							} else{
								parityTuningLoggerTesting('... ' . _('outside active period so needs pausing'));
								parityTuningPause(_('outside increment window'),$parityTuningCfg['parityTuningNotify']);
								parityTuningLoggerTesting(_('Pausing automatic parity check'));
							}
						}
					}
				}
			}
		}
		parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);
		if ($parityTuningAction == 'check') suppressMonitorNotification();
		break;

    case 'unmounting_disks'://	The network services have been stopped, about to unmount
							// the disks and user shares.  The disks have been spun up and
							// a "sync" executed, but no disks un-mounted yet
		break;

	case 'stopping_array':	// The disks and user shares have been unmounted, 
		parityTuningLoggerDebug(_('Array stopping'));
		suppressMonitorNotification();
		createMarkerFile(PARITY_TUNING_STOPPING_FILE);
		break;

	//	Runs when the Stop button is used to stop the array 
	//	OR when the shutdown/reboot buttons are used.
	
    case 'stopping':
        parityTuningLoggerDebug(_('Array stopping'));
		suppressMonitorNotification();
		createMarkerFile(PARITY_TUNING_STOPPING_FILE);
        if (!$parityTuningActive) {
			// We need to know if this was a second event after array stopped
			if (! file_exists(PARITY_TUNING_RESTART_FILE)) {
				parityTuningLoggerDebug (_('No array operation in progress and no restart information saved'));
				parityTuningProgressAnalyze();
			} else {
				parityTuningLoggerDebug (_('No array operation in progress but restart information saved'));
			}
        } else {
			parityTuningLoggerDebug (sprintf(_('Array stopping while %s was in progress %s'), $parityTuningDescription, parityTuningCompleted()));
		    parityTuningProgressWrite('STOPPING');
			sleep(1);
			if (! $parityTuningCfg['parityTuningRestart']) {
				parityTuningLoggerTesting('Restart option not set');
				parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);
			} else {
				parityTuningLoggerTesting('Restart option set');
				parityTuningLoggerTesting("parityTuningAction=$parityTuningAction");
				$restart = 'mdResync=' . $var['mdResync'] . "\n"
						   .'mdResyncPos=' . $var['mdResyncPos'] . "\n"
						   .'mdResyncSize=' . $var['mdResyncSize'] . "\n"
						   .'mdResyncAction=' . $var['mdResyncAction'] . "\n"
						   .'mdResyncCorr=' . $var['mdResyncCorr'] . "\n"
						   .'startMode=' . $var['startMode'] . "\n"
						   .'triggerType=' . operationTriggerType() . "\n";
				file_put_contents (PARITY_TUNING_RESTART_FILE, $restart);
				parityTuningLoggerTesting('Restart information ($restart) saved to ' 
								. parityTuningMarkerTidy(PARITY_TUNING_RESTART_FILE));
				parityTuningProgressWrite('PAUSE (RESTART)');
				sendNotification(_('Array stopping: Restart will be attempted on next array start'), $parityTuningDescription
				.parityTuningCompleted());	
			}
			suppressMonitorNotification();
        }
    	break;


	//	Runs when system stopped.
	//	Occurs at end of cmdStop execution, or if cmdStart failed.
	//	The array has been stopped.
	
	case 'stopped':
	    createMarkerFile(PARITY_TUNING_TIDY_FILE);
		parityTuningDeleteFile(PARITY_TUNING_STARTING_FILE);
		parityTuningDeleteFile(PARITY_TUNING_STOPPING_FILE);
		sleep(1);  // Give some time for file operations to complete
		if (!file_exists(PARITY_TUNING_RESTART_FILE)) {
			parityTuningProgressAnalyze();
			parityTuningInactiveCleanup();
		}
		suppressMonitorNotification();
		break;

//-------------------------------- CLI Options ---------------------------------------
// 					Options that are only currently for CLI use

    case 'analyze':
        parityTuningProgressAnalyze();
        break;

CLI_Status:
    case 'status':
	    $msg = _('Status').': ';
		if (! $parityTuningStarted) {
			$msg .= _('Array not yet started');
		} else {
			if (file_exists(PARITY_TUNING_RESTART_FILE)) {
				$msg .= _('Restart pending');
			} else if (isArrayOperationActive()) {
				$msg .= $parityTuningDescription . ($parityTuningPaused ? ' ' . _('PAUSED') : '') . parityTuningCompleted();
			} else {
				$msg .= _('No array operation currently in progress');
			}
		}
		parityTuningLoggerCLI($msg);
		break;

    case 'check':
        $command = scheduledCheckMode();
        parityTuningLoggerCLI(sprintf(_('using scheduled mode of %s'),$command),
								PARITY_TUNING_LOGGING_DEBUG);
        // fallthru now we know the mode to use
    case 'correct':
    case 'nocorrect':
		if (!$parityTuningStarted || file_exists(PARITY_TUNING_RESTART_FILE)) goto CLI_Status;
        if (isArrayOperationActive()) {
            parityTuningLoggerCLI(sprintf(_('Not allowed as %s already running'),
									$parityTuningDescription));
            break;
        }
        $parityTuningCorrecting =($command == 'correct') ? true : false;
		// TODO:  Consider supporting a parameter to specify start point (sector or %) 
		exec("/usr/local/sbin/mdcmd check $command");
        loadVars(10);		// Need to give time for the operation to actually start.
	    parityTuningLoggerCLI(actionDescription($parityTuningAction) . ' ' . _('Started'));
        if ($parityTuningAction == 'check' && ( $command == 'correct')) {
            if ($parityTuningNoParity) {
            	parityTuningLoggerCLI(_('Only able to start a Read-Check as no parity drive present'));
            } else {
            	parityTuningLoggerCLI(_('Only able to start a Read-Check due to number of disabled drives'));
            }
        }
	    goto CLI_Status;

    case 'cancel':		// CLI Cancel request
        parityTuningLoggerCLI(_('Cancel request'));
        if (isArrayOperationActive()) {
            parityTuningLoggerTesting ('mdResyncAction=' . $parityTuningAction);
			exec('/usr/local/sbin/mdcmd nocheck cancel');
            parityTuningLoggerCLI (sprintf(_('%s cancel request sent %s'), $parityTuningDescription, parityTuningCompleted()), PARITY_TUNING_LOGGING_DEBUG);
            waitForOperation(false);
            // If it is still running then the monitor records the cancel when it is done
            if (!$parityTuningActive) {
                parityTuningProgressWrite('CANCELLED');
                parityTuningLoggerCLI(sprintf(_('%s Cancelled'),$parityTuningDescription));
                parityTuningProgressAnalyze();
                parityTuningInactiveCleanup();
            }
        }

        goto CLI_Status;

    case 'stop':
		if ($parityTuningStartStop) {
			parityTuningLoggerCLI(_('Stop array issued via Command Line'));
			exec('emcmd cmdStop=Stop');
		} else {
			parityTuningLoggerCLI(_('Requires Unraid 6.10.3 or later'));
		}
		break;
    case 'start':
		if ($parityTuningStartStop) {
			parityTuningLoggerCLI(_('Start array issued via Command Line'));
			exec('emcmd cmdStart=Start');
		} else {
			parityTuningLoggerCLI(_('Requires Unraid 6.10.3 or later'));
		}
		break;

	// Potential Unraid event types on which no action is (currently) 
	// being taken by this plugin?
	// They are being caught at the moment so we can see when they actually occur.
	// The following could be commented out as not used by the plugin
	// (but still useful to see when these event fire)

	case 'driver_loaded':
	case 'disks_mounted':	// The disks and user shares (if enabled) are mounted.
	case 'svcs_restarted':	// Occurs as a result of changing/adding/deleting a share.
							//	The network services are started and may be 
							//	exporting different share(s).
	case 'docker_started':	// The docker service is enabled and started.
	case 'libvirt_started':	// The libvirt service is enabled and started.
    case 'stopping_svcs':	// About to stop network services
    case 'stopping_libvirt'://	About to stop libvirt
    case 'stopping_docker':	// About to stop docker
    	break;
			
    // Finally the error/usage case.   Hopefully we never get here in normal running when not using CLI
    default:
        parityTuningLoggerCLI ('');       // Blank line to help break up debug sequences
        if (! in_array(strtolower($command), ['help', '--help'])) parityTuningLoggerCLI (_('ERROR') . ': ' . _('Unrecognized option').' '.$command);
        parityTuningLoggerCLI (_('Usage') . ': ' . basename($argv[0]) . ' <' . _('action') . '>');
		parityTuningLoggerCLI (_('where action is one of'));
		parityTuningLoggerCLI ('  pause            ' . _('Pause a running array operation'));
		parityTuningLoggerCLI ('  resume           ' . _('Resume a paused array operation'));
		parityTuningLoggerCLI ('  analyze          ' . _('Analyze results from an array operation'));
		parityTuningLoggerCLI ('  check            ' . _('Start a parity check with scheduled settings'));
		parityTuningLoggerCLI ('  correct          ' . _('Start a correcting parity check'));
		parityTuningLoggerCLI ('  nocorrect        ' . _('Start a non-correcting parity check'));
		parityTuningLoggerCLI ('  status           ' . _('Show the status of a running parity check'));
		parityTuningLoggerCLI ('  cancel           ' . _('Cancel a running parity check'));
		parityTuningLoggerCLI ('  start            ' . _('Start the array'));
		parityTuningLoggerCLI ('  stop             ' . _('Stop the array'));

		if ($parityTuningCfg['parityTuningLogging'] > 1) {
			parityTuningLoggerCLI ('');
			parityTuningLoggerCLI ('The following are also available for testing purposes only');
			parityTuningLoggerCLI ('  updatecron      Update cron table entries');
			parityTuningLoggerCLI ('  config          Write current settings to syslog');
			parityTuningLoggerCLI ('  partial         Start a partial parity check');
		}

		parityTuningLoggerCLI ($parityTuningVersion);
		if (! $parityTuningCLI) {
        	parityTuningLogger (_('Command Line was') . ':');
        	$cmd = ''; for ($i = 0; $i < count($argv) ; $i++) $cmd .= $argv[$i] . ' ';
        	parityTuningLoggerDebug($cmd);
        	parityTuningProgressWrite('UNKNOWN');
        }
        break;
} // End of $command switch
// On its own, as cron leaves out the next run of a job while the last one still runs
if (in_array(strtolower($command), ['monitor', 'resume', 'started']) && endIsNear()) exec(PARITY_TUNING_PHP_FILE . ' "waitforend" > /dev/null 2>&1 &');
spacerDebugLine(false, $command);
exit(0);

// Output a message to the console if running in CLI mode.
// An optional parameter specifies if it should also be written to the log file (and at what level)

//       ~~~~~~~~~~~~~~~~~~~~~
function parityTuningLoggerCLI($string, $logging=PARITY_TUNING_LOGGING_BASIC) {
//       ~~~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCLI;
	$msg = ($parityTuningCLI ? 'CLI: ' : '') . $string;
	switch ($logging) {
		case PARITY_TUNING_LOGGING_BASIC:
			parityTuningLogger($msg); break;
		case PARITY_TUNING_LOGGING_DEBUG:
			parityTuningLoggerDebug($msg); break;
		case PARITY_TUNING_LOGGING_TESTING:
			parityTuningLoggerTesting($msg); break;
		default:
	}
	if (($parityTuningCLI)) echo $string . "\n";
}

// -------------------------------- Support Functions  -------------------------------------


// Helps break debug information into blocks to identify entries for a given entry point

//       ~~~~~~~~~~~~~~~
function spacerDebugLine($start, $cmd) {
//       ~~~~~~~~~~~~~~~
    // Not sure if this should be active at DEBUG level or only at TESTING level?
    parityTuningLoggerTesting ('----------- ' . strtoupper($cmd) . ($start ? ' begin' : ' end') . ' ------');
}

// Convert an array of drive names/temperatures into a simple list
// for display.  If the drives to list are not supplied as a
// parameter attempt to get them from a saved file on the flash.
//       ~~~~~~~~~~
function listDrives($drives = null) {
//       ~~~~~~~~~~
	global $parityTuningTempUnit;
	$msg = '';
	if (is_null($drives)) {
		$msg = file_get_contents(PARITY_TUNING_HOT_FILE);
		if ($msg == false) $msg = '';
	} else {
		foreach ($drives as $key => $value) {
			$msg .= $key . '(' . ($value=='*'?'*':tempInDisplayUnit($value) . $parityTuningTempUnit) . ') ';
		}
	}
    return $msg;
}

// Get the temperature in display units from Celsius

//		 ~~~~~~~~~~~~~~~~~
function tempInDisplayUnit($temp) {
//		 ~~~~~~~~~~~~~~~~~
	global $parityTuningTempUnit;
	if ($parityTuningTempUnit == 'C') {
		return $temp;
	}
	return round(($temp * 1.8) + 32);
}

// A number of degrees from the settings page, which are in the display unit, in Celsius

function tempMargin($setting) {
	global $parityTuningCfg, $parityTuningTempUnit;
	return (int)$parityTuningCfg[$setting] / ($parityTuningTempUnit == 'C' ? 1 : 1.8);
}



// Write an entry to the progress file that is used to track increments
// This file is created (or added to) any time we detect a running array operation
// It is removed any time we detect there is no active operation so it contents track the operation progress.
// 
// Return values
//    1 (true)  Write was OK
//    0 (false)	Write was ignored or failed

//       ~~~~~~~~~~~~~~~~~~~~~~~~~
function parityTuningProgressWrite($msg, $filename=PARITY_TUNING_PROGRESS_FILE) {
//       ~~~~~~~~~~~~~~~~~~~~~~~~~
	global $var, $parityTuningDescription;
	global $parityTuningAction, $parityTuningCorrecting;
	
    parityTuningLoggerTesting ($msg . ' record to be written');
	loadVars();	// Ensure these are up-to-date;
    // List of fields we save for progress.
	// Might not all be needed but better to have more information than necessary
	$progressFields = array('sbSynced','sbSynced2','sbSyncErrs','sbSyncExit',
	                       'mdState','mdResync','mdResyncPos','mdResyncSize','mdResyncCorr','mdResyncAction' );

    // Not strictly needed to have header but a useful reminder of the fields saved
    if (! is_readable($filename)) {
		parityTuningDeleteFile($filename);	// One that cannot be read counts as none
		copy (PARITY_TUNING_EMHTTP_DISKS_FILE, PARITY_TUNING_DISKS_FILE);
		parityTuningLoggerTesting('Current disks information saved to ' . parityTuningMarkerTidy(PARITY_TUNING_DISKS_FILE));
        $line = 'type|date|time|';
        foreach ($progressFields as $name) $line .= $name . '|';
        $line .= "Description\n";
		file_put_contents($filename, $line);
		parityTuningLoggerTesting ('written header record to  ' . parityTuningMarkerTidy($filename));
		// What started the operation comes first, also if it is paused before the monitor has seen it
		if (preg_match('/^(PAUSE|RESUME|STOPPING)/', $msg)) parityTuningProgressWrite(operationTriggerType());
    }
	//	It appears that under some conditions an attempt could be made to write a
	//  duplicate of the last entry.   If so ignore this attempt and return a failure.

	$lines = file($filename);
	$lineCount = count($lines);
	if (startswith($lines[$lineCount-1],$msg)) {
		parityTuningLoggerTesting("record $lineCount in progress file already $msg");
		return 0;
	}
	
	// Now get on with adding new entry
    $line = $msg . '|' . date(PARITY_TUNING_DATE_FORMAT) . '|' . time() . '|';
    foreach ($progressFields as $name) $line .= $var[$name] . '|';
    $line .= "$parityTuningDescription|\n";
	file_put_contents($filename, $line, FILE_APPEND | LOCK_EX);
    parityTuningLoggerTesting ("written $msg as record $lineCount to " . parityTuningMarkerTidy($filename));
	return 1;
}

//  Function that looks to see if a previously running array operation has finished.
//  If it has analyze the progress file to create a history record.
//  We then update the standard Unraid history file.  
//	If needed we patch an existing record.

//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~
function parityTuningProgressAnalyze() {
//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCfg, $var;
	global $parityTuningSizeInHistory;

    // TODO: This may need revisiting if decided that partial checks should be recorded in History
    if (parityTuningPartial()) {
        parityTuningLoggerTesting(' ignoring progress file as was for partial check');
    	parityTuningDeleteFile(PARITY_TUNING_PROGRESS_FILE);
		return;
    }
	// This is safety check - in ideal world we would not get here
    if (file_exists(PARITY_TUNING_RESTART_FILE)) {
	    parityTuningLoggerTesting(' restart pending - so not time to analyze progress');
        return;
    }
    if (! file_exists(PARITY_TUNING_PROGRESS_FILE)) {
        parityTuningLoggerTesting('No progress file to analyze');
        return;
    }
	// This is safety check - in ideal world we would not get here
    if ($var['mdResyncPos'] != 0) {
        parityTuningLoggerTesting(' array operation still running - so not time to analyze progress');
        return;;
    }
    spacerDebugLine(true, 'PROGRESS_ANALYZE');
    parityTuningLoggerTesting('Previous array operation finished - analyzing progress information to create history record');

	$shutdown = file_exists(PARITY_TUNING_SHUTDOWN_FILE);	// before the save: after it another run of this plugin may tidy it up
	// The following should always work unless race condition happens.
	if (! parityTuningProgressSave()) {
		parityTuningLoggerDebug('Abandon analyze');
		goto exit_analyze;
	}
    // Work out history record values
    $lines = file(PARITY_TUNING_PROGRESS_SAVE);

    if ($lines == false){
        parityTuningLoggerDebug('failure reading Progress file - analysis abandoned');
        goto exit_analyze;;        // Cannot analyze a file that cannot be read!
    }
    // Check if file was completed
    // TODO:  Consider removing this check when analyze fully debugged
    if (count($lines) < 2) {
        parityTuningLoggerDebug('Progress file appears to be incomplete');
        goto exit_analyze;;
    }
    $line = $lines[count($lines) - 1];
    if ((! startsWith($line,'COMPLETED')) && (!startsWith($line,'CANCELLED')) && (!startsWith($line,'ABORTED'))) {
        parityTuningLoggerDebug("missing completion line in Progress file - add end TYPE and restart analyze");
        parityTuningProgressWrite('COMPLETED',PARITY_TUNING_PROGRESS_SAVE);
		$lines = file(PARITY_TUNING_PROGRESS_SAVE);	// Reload file
    }
    $elapsed = $corrected = $earlierErrors = $size = 0;
    $firstStart = $thisStart = $thisFinish = $thisOffset = 0;
    $exitCode = 0;
	$runs = [];
	$cutOff = false;

	$triggerType = '';
    $mdResyncAction = '';
	$startAction = '';		// This is to handle case where COMPLETE record has wrong type
    foreach ($lines as $line) {
    	parityTuningLoggerTesting("$line");
        list($op,$stamp,$timestamp,$sbSynced,$sbSynced2,$sbSyncErrs, $sbSyncExit, $mdState,
             $mdResync, $mdResyncPos, $mdResyncSize, $mdResyncCorr, $mdResyncAction, $desc) = explode ('|',$line);
		if ($op === 'type') {
			parityTuningLoggerTesting("ignore header record");
			continue;
		};
		// A progress file can have a time offset which we can determine by comparing text and binary timestamps
		// (This will only be relevant when testing Progress files submitted as part of a problem report)
        if (! $runs) {
        	$temp = stampTime($stamp);
			if ($temp) {		// ignore any heading line
				// parityTuningLoggerTesting ("Progress temp = $temp, timestamp=$timestamp");
				$thisOffset = $temp - $timestamp;  // This allows for diagnostic files from a different timezone when debugging
				if ($thisOffset != 0) parityTuningLoggerTesting ("Progress time offset = $thisOffset seconds");
			}
        }
		// Unraid can show those of a parity check, or none, once the operation is over
		if ($mdResyncPos || ! $size) {
			$size = $mdResyncSize;
			$correcting = $mdResyncCorr;
		}
		if ($startAction == '') $startAction = $mdResyncAction;
	
        switch ($op) {
        	case 'SCHEDULED':
        			$triggerType = $op;
        			break;
        	case 'AUTOMATIC':
			        $triggerType = $op;
					break;
        	case 'MANUAL':
        	        $triggerType = $op;
        	        break;
        	case 'UNKNOWN':
        	case 'type':    // TODO: This record type could probably be removed when debugging complete
        			break;

            case 'STARTED':		// a run is counted at its end
			case 'RESUME (COOL)':
            case 'RESUME':
			case 'RESUME (MANUAL)':
                    break;

            case 'RESUME (RESTART)':	// Unraid counts from 0 again
                    $earlierErrors = $corrected;
                    break;

			case 'PAUSE (HOT)':
			case 'COMPLETED':
			case 'CANCELLED':
            case 'PAUSE':
			case 'PAUSE (MANUAL)':
            case 'PAUSE (RESTART)':
            case 'STOPPING':
                    if ($sbSyncErrs) $corrected = $earlierErrors + $sbSyncErrs;
                    $exitCode = $sbSyncExit;
                    $thisStart = $sbSynced + $thisOffset;
                    $thisFinish = (($sbSynced2 == 0) ? $timestamp : $sbSynced2) + $thisOffset;
					if (! $runs) $firstStart = $thisStart;
					// The end of one run can have several records: the first is right, unless the run went on after it.
					// Each run has its own start time in sbSynced
					if (! isset($runs[$sbSynced]) || ($op == 'COMPLETED' && ($cutOff || $sbSyncExit == 0))) $runs[$sbSynced] = $thisFinish - $thisStart;
					$cutOff = $op == 'STOPPING' && ! $sbSynced2;
					$duration = array_sum($runs);
					$increments = count($runs);
                    $elapsed = $thisFinish - $firstStart;
					parityTuningLoggerTesting("thisStart=$thisStart, thisFinish=$thisFinish, increments=$increments, duration=$duration, elapsed=$elapsed, corrected=$corrected, exitCode=$exitCode");
                    break;

            case 'RESTART CANCELLED':
        	case 'ABORTED': // Indicates that a parity check has been aborted due to unclean shutdown,
        					// (or Unraid version too old) so ignore this record
					$exitCode = -5;
					goto END_PROGRESS_FOR_LOOP;
            // TODO:  Included for completeness although could possibly be removed when debugging complete?
            default :
                    parityTuningLoggerDebug ("unexpected progress record type: $op");
                    break;
        } // end switch
    }  // end foreach
END_PROGRESS_FOR_LOOP:
    switch ($exitCode) {
    	case 0:  $exitStatus = _("finished");
    			 break;
        case -4: $exitStatus = _("canceled");
                 break;
        case -5: $exitStatus = _("aborted");
        		 break;
        default: $exitStatus = _("exit code") . ": " . $exitCode;
        		 break;
    }
		
	if (! $runs) {
    	parityTuningLoggerTesting('no increments found so no need to patch history file');
    } else if ($exitCode == -5) {
		// TODO:	Not sure about this - may want to revisit
    	parityTuningLoggerTesting('aborted so no need to patch history file');
    } else {
		parityTuningLoggerTesting("ProgressFile start:" . date(PARITY_TUNING_DATE_FORMAT,$thisStart) . ", finish:" . date(PARITY_TUNING_DATE_FORMAT,$thisFinish) . ", $exitStatus");
		$unit='';
		global $display, $dynamixCfg;
		$display = $dynamixCfg['display'];
		// Only known for an operation that finished: the place that another one reached is not kept. Unraid lists 0 as well
		$speed = $exitCode == 0 ? my_scale($size * (1024 / max(1, $duration)), $unit, 1) . " $unit/s" : 0;
		parityTuningLoggerTesting("totalSectors: $size, duration: $duration, speed: $speed");
		// send Notification about operation
		$actionType = actionDescription($startAction, $correcting, $triggerType, true);
		$msg  = sprintf(_('%s %s (%d %s)'),
						$actionType, $exitStatus, $corrected, _('errors'));
		$desc = sprintf(_('%s %s, %s %s, %s %d, %s %s'),
						_('Elapsed Time'),this_duration($elapsed),
						_('Runtime'), this_duration($duration),
						_('Increments'), $increments,
						_('Average Speed'), $speed ?: _('Unavailable'));
		parityTuningLogger($msg);
		parityTuningLogger($desc);
		waitForUnraidMonitor();
		suppressMonitorNotification();		// first, as the plugin's own can take some seconds to send
		sendNotification($msg, $desc, (($exitCode == 0 && $corrected == 0) ? 'normal' : 'alert'));
		
		// Now we want to patch the entry in the standard parity history file
		$lines = historyLines();
		if ($lines === false) {
			parityTuningLogger(_('Parity history could not be read so this operation has not been added to it'));
		} else {
			$index = historyLineIndex($lines, $thisStart, $thisFinish);
			$gendate = date(PARITY_TUNING_DATE_FORMAT,$thisFinish);
			if ($gendate[9] == '0') $gendate[9] = ' ';  // change leading 0 to leading space
			if ($index === null) {
				// The same date as Unraid would use, so it sees this line as its own and does not add a second one
				$index = count($lines);
			} else {
				list($gendate, , , $exitCode, $logerrors) = explode('|', $lines[$index]);
				if ($logerrors > $corrected) $corrected = $logerrors;
			}
			$generatedRecord = $gendate.'|'.$duration.'|'.$speed.'|'.$exitCode.'|'.$corrected.'|'.$startAction;
			// Extra field included as standard on Unraid 6.11 or later
			if ($parityTuningSizeInHistory) $generatedRecord .= '|'.$size;
			$generatedRecord .= '|'.$elapsed.'|'.$increments.'|'.$actionType;
			parityTuningLoggerTesting('history line ' . ($index + 1) . ' of ' . count($lines) . ' set to: ' . $generatedRecord);
			$lines[$index] = $generatedRecord;
			file_put_contents(PARITY_TUNING_HISTORY_FILE . '.log', $generatedRecord . "\n", FILE_APPEND);  // Save for debug purposes
			if (writeHistoryLines($lines)) {
				// Unraid's own times of this operation: it only removes them if it adds the line itself, and else takes them for those of the next one
				parityTuningDeleteFile('/var/tmp/stamps.ini');
				parityTuningDeleteFile('/var/tmp/resync.ini');
			}
		}
	}
	updateCronEntries();
exit_analyze:
	// Not after one that was cancelled, stopped or cut off
	if ($shutdown && isset($exitCode) && $exitCode == 0) parityTuningShutdown(_('Array operation completed'));
	spacerDebugLine(false, 'PROGRESS_ANALYZE');
}

// This function renames the current progress file in preperation to analyzing it.
// It can also be useful for support purposes to have a recovrd of the actions 
// detected during the previous array operation.

//       ~~~~~~~~~~~~~~~~~~~~~~~~	
function parityTuningProgressSave() {
//       ~~~~~~~~~~~~~~~~~~~~~~~~
	if (@rename (PARITY_TUNING_PROGRESS_FILE, PARITY_TUNING_PROGRESS_SAVE)) {
		parityTuningLoggerDebug('Old progress file available as ' . PARITY_TUNING_PROGRESS_SAVE);
		return 1;
	} else {
		// I think This should only happen if there is a race condition occuring?
		parityTuningLoggerDebug('rename of progress file failed');
		return 0;
	}
}

// The times saved when the array was last stopped during this operation. Without them it is taken to have stopped now

function stoppingRecord() {
	$stops = preg_grep('/^STOPPING\|/', @file(PARITY_TUNING_PROGRESS_FILE) ?: []);
	list(, , $time, $synced, $synced2) = $stops ? explode('|', end($stops)) : ['', '', time(), 0, 0];
	return ['time' => $time, 'sbSynced' => $synced, 'sbSynced2' => $synced2];
}

// The time in the date that starts a history line or is held in a progress record, false if it is not a date

//       ~~~~~~~~~~~~~~~~~
function stampTime($stamp) {
//       ~~~~~~~~~~~~~~~~~
	return strtotime(substr($stamp, 9, 3) . substr($stamp,4,4) . substr($stamp,0,5) . substr($stamp,12));
}

// The lines of the parity history, none if there is no history yet, false if it cannot be read

//       ~~~~~~~~~~~~
function historyLines() {
//       ~~~~~~~~~~~~
	return file_exists(UNRAID_PARITY_HISTORY_FILE) ? file(UNRAID_PARITY_HISTORY_FILE, FILE_IGNORE_NEW_LINES) : [];
}

// Which line Unraid added for an operation that ended after $start and by $finish.
// null if there is none: Unraid only adds one while a page of its GUI is open

//       ~~~~~~~~~~~~~~~~
function historyLineIndex($lines, $start, $finish) {
//       ~~~~~~~~~~~~~~~~
	foreach ($lines as $index => $line) {
		$fields = explode('|', $line);
		$time = stampTime($fields[0]);
		if (count($fields) >= 5 && $time > $start && $time <= $finish) return $index;
	}
	return null;
}

// Replaces the file only once the new one is complete, so that a full flash drive cannot lose the history

//       ~~~~~~~~~~~~~~~~~
function writeHistoryLines($lines) {
//       ~~~~~~~~~~~~~~~~~
	$text = $lines ? implode("\n", $lines) . "\n" : '';
	$new = PARITY_TUNING_HISTORY_FILE . '.new';
	if (file_exists(UNRAID_PARITY_HISTORY_FILE)) copy(UNRAID_PARITY_HISTORY_FILE, PARITY_TUNING_HISTORY_FILE . '.old');	// for debugging
	if (file_put_contents($new, $text) !== strlen($text) || !rename($new, UNRAID_PARITY_HISTORY_FILE)) {
		parityTuningLogger(_('Parity history could not be written so it has not been changed'));
		return false;
	}
	return true;
}

//	Remove the entries at the end of the Parity History file that are for a cancel since the time given

//       ~~~~~~~~~~~~~~~~~~~~~~~~~~
function removeHistoryCancelEntries($since) {
//       ~~~~~~~~~~~~~~~~~~~~~~~~~~
	$lines = historyLines() ?: [];
	$count = count($lines);
	while ($lines && strpos(end($lines),'|-4|') && stampTime(explode('|', end($lines))[0]) >= $since) {
		parityTuningLoggerTesting ('Removing Cancelled entry from History: ' . array_pop($lines));
	}
	if (count($lines) < $count) writeHistoryLines($lines);
}

// /following 2 functions copied from parity history script

//       ~~~~~~~~
function this_plus($val, $word, $last) {
//       ~~~~~~~~
  return $val>0 ? (($val||$last)?($val.' '.$word.($last?'':', ')):'') : '';
}

//       ~~~~~~~~~~~~
function this_duration($time) {
//       ~~~~~~~~~~~~
  if (!$time) return 'Unavailable';
  $days = floor($time/86400);
  $hmss = $time-$days*86400;
  $hour = floor($hmss/3600);
  $mins = ((int)($hmss/60))%60;
  $secs = $hmss%60;
  return this_plus($days,_('day'),($hour|$mins|$secs)==0).this_plus($hour,_('hr'),($mins|$secs)==0).this_plus($mins,_('min'),$secs==0).this_plus($secs,_('sec'),true);
}

// The errors found so far. Unraid counts from 0 again after an array restart

function errorCount() {
	global $parityTuningErrors;
	$count = (int)$parityTuningErrors;
	$earlier = [];
	foreach (preg_grep('/^PAUSE \(RESTART\)/', @file(PARITY_TUNING_PROGRESS_FILE) ?: []) as $record) {
		list(, , , $synced, , $errors) = explode('|', $record);
		$earlier[$synced] = (int)$errors;		// Once for each array stop
	}
	return $count + array_sum($earlier);
}

function opWithErrorCount ($op) {
	$errors = errorCount();
	return ($op . ($errors > 0 ? " ($errors " . _('errors') . ')' : ''));
}

// send a notification without checking if enabled in plugin settings
// (assuming even enabled at the system level)

//       ~~~~~~~~~~~~~~~~
function sendNotification($msg, $desc = '', $type='normal', $link='/Settings/Scheduler') {
//       ~~~~~~~~~~~~~~~~
	global $dynamixCfg, $docroot;
	global $parityTuningServer;
    parityTuningLogger (_('Send notification') . ': ' . "$msg: $desc (type=$type link=$link)");
    if ($dynamixCfg['notify']['system'] == "" ) {
    	parityTuningLogger ('... ' . _('but suppressed as system notifications do not appear to be enabled'));
    } else {
        $cmd = $docroot. '/webGui/scripts/notify'
        	 . ' -e ' . (escapeshellarg(parityTuningPartial() ? "Parity Problems Assistant" : "Parity Check Tuning NG"))
        	 . ' -i ' . escapeshellarg($type)
	    	 . ($link == '' ? '' : ' -l ' . escapeshellarg($link))
	    	 . ' -s ' . escapeshellarg('[' . $parityTuningServer . "] $msg")
	         . ($desc == '' ? '' : ' -d ' . escapeshellarg($desc));
    	parityTuningLoggerTesting ('... ' . _('using') . ' ' . $cmd);
		waitToNotify();
    	exec ($cmd);
    }
}

// Unraid drops a second notification of the same second, also if another process of this plugin sent the first.
// Its script takes the time once it runs, which can be a second later, so leave two seconds between them

function waitToNotify() {
	$last = @fopen(PARITY_TUNING_NOTIFIED_FILE, 'c+');
	if (!$last || !flock($last, LOCK_EX)) return;
	$free = min((int)fread($last, 20), time()) + 2;	// min: the clock may have been set back
	if (time() < $free) time_sleep_until($free);
	rewind($last);
	fwrite($last, time());
	fclose($last);
}

// send a notification without checking if enabled.  Always add point reached.

//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
function sendNotificationWithCompletion($op, $desc = '', $type = 'normal') {
//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningDescription;
    sendNotification ($op, $desc . (strlen($desc) > 0 ? '<br>' : '') . $parityTuningDescription . parityTuningCompleted(), $type);
}

// Send a notification if increment notifications enabled

//       ~~~~~~~~~~~~~~~~~~~~~
function sendArrayNotification ($op, $type='normal', $desc=null) {
//       ~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCfg, $parityTuningDescription;
	$op = opWithErrorCount($op);
    parityTuningLoggerTesting("ArrayNotification($op)");
    if ($parityTuningCfg['parityTuningNotify'] == 0) {
        parityTuningLoggerTesting ('... ' . _('but suppressed as notifications do not appear to be enabled for pause/resume'));
        parityTuningLogger($op . ": " . $parityTuningDescription
    							 	  . parityTuningCompleted());		// Simply log message if not notifying
        return;
    }
    sendNotificationWithCompletion($op,'',$type);
}

// Send a notification if temperature related notifications enabled

//       ~~~~~~~~~~~~~~~~~~~~
function sendTempNotification ($op, $desc, $type='normal') {
//       ~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCfg;
    parityTuningLoggerTesting("Heat notification message: $op: $desc");
    if ($parityTuningCfg['parityTuningHeatNotify'] == '0') {
        parityTuningLogger($op);			// Simply log message if not notifying
        parityTuningLogger($desc);
        return;
    }
    sendNotificationWithCompletion($op, $desc, $type);
}

// A run of Unraid's monitor writes back at its end what it had read at its start, so what is cleared meanwhile returns

//       ~~~~~~~~~~~~~~~~~~~~
function waitForUnraidMonitor() {
//       ~~~~~~~~~~~~~~~~~~~~
	for ($i = 0; $i < 20 && exec("pgrep -f 'dynamix/scripts/[m]onitor( |$)' 2>/dev/null") != ''; $i++) sleep(1);
}

// Suppress notifications about array operations from monitor task
// (duplicate processing from task but without notification specific steps)
// Should also stop monitor from adding parity history entries
// TODO: Check for each Unraid release that there are not version dependent changes

//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~
function suppressMonitorNotification() {
//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~
  global $var;

  $ram    = "/var/local/emhttp/monitor.ini";
  $rom    = "/boot/config/plugins/dynamix/monitor.ini";
  $saved  = @parse_ini_file($ram,true) ?: [];
  $item = 'array';
  $name = 'parity';
  $last = $saved[$item][$name] ?? '';
  if ($var['mdResyncPos']) {
    if (!$last) {
      if (strstr($var['mdResyncAction'],"recon")) {
        $last = 'Parity sync / Data rebuild';
      } elseif (strstr($var['mdResyncAction'],"clear")) {
        $last = 'Disk clear';
      } elseif ($var['mdResyncAction']=="check") {
        $last = 'Read check';
      } elseif (strstr($var['mdResyncAction'],"check")) {
        $last = 'Parity check';
      }
      $saved[$item][$name] = $last;
    }
    parityTuningLoggerTesting ("suppressed builtin $last started notification");
  } else {
    if ($last) {
      parityTuningLoggerTesting ("suppressed builtin $last finished notification");
      unset($saved[$item][$name]);
    }
  }

  // save new status
  if ($saved) {
    $text = '';
    foreach ($saved as $item => $block) {
      if ($block) $text .= "[$item]\n";
      foreach ($block as $key => $value) $text .= "$key=\"$value\"\n";
    }
    if ($text) {
      if ($text != @file_get_contents($ram)) file_put_contents($ram, $text);
      if (!file_exists($rom) || exec("diff -q $ram $rom")) file_put_contents($rom, $text);
    } else {
      @unlink($ram);
      @unlink($rom);
    }
  }
}


// Remove the files (if present) that are used to indicate trigger type for array operation

//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~
function parityTuningInactiveCleanup() {
//       ~~~~~~~~~~~~~~~~~~~~~~~~~~~
	$ret  = parityTuningDeleteFile(PARITY_TUNING_PARTIAL_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_SCHEDULED_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_MANUAL_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_AUTOMATIC_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_HOT_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_WAITING_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_SHUTDOWN_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_TIDY_FILE);
	$ret |= parityTuningDeleteFile(PARITY_TUNING_RESTART_FILE);
	if ($ret) updateCronEntries();
	return $ret;
}

// Why the saved range cannot be checked, '' if it can (the page refuses more, see checkStartEnd)

function parityTuningPartialRangeFault() {
	global $parityTuningCfg;
	foreach (['parityProblemStartSector', 'parityProblemEndSector'] as $point) {
		if (!ctype_digit($parityTuningCfg[$point])) return _('Start or end point not valid');
	}
	return $parityTuningCfg['parityProblemEndSector'] < $parityTuningCfg['parityProblemStartSector'] ? _('The end point must not be before the start') : '';
}

//  give the range for a partial parity check (in sectors or percent as appropriate)

//       ~~~~~~~~~~~~~~~~~~~~~~~~
function parityTuningPartialRange() {
//       ~~~~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCfg;
	if ($parityTuningCfg['parityProblemType'] == "sector") {
		$range = _('Sectors') . ' ' . $parityTuningCfg['parityProblemStartSector'] . '-' .  $parityTuningCfg['parityProblemEndSector'];
	} else {
		$range = $parityTuningCfg['parityProblemStartPercent'] . '%-' . $parityTuningCfg['parityProblemEndPercent'] . '%';
	}
	return _('Range') . ': ' . $range;
}

//       ~~~~~~~~~~~~~~~~~~~~~
function parityTuningCompleted() {
//       ~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningSize, $parityTuningPos;

    $ret = ' ('
    	   . (($parityTuningSize > 0)
    				? sprintf ("%.1f", ($parityTuningPos/$parityTuningSize*100)) : '0' )
    	   . '% ' .  _('completed') . ')';
	parityTuningLoggerTesting("pos= parityTuningPos, size=$parityTuningSize, $ret");
	return $ret;
}

// Confirm that a pause or resume is valid according to user settings
// and the type of array operation currently in progress

//       ~~~~~~~~~~~~~~~~
function configuredAction() {
//       ~~~~~~~~~~~~~~~~
	global $parityTuningCfg;
	global $parityTuningAction, $parityTuningDescription;
	global $parityTuningCorrecting;

	if (splitByUnraid($parityTuningAction)) return false;

	// check configured options against array operation type in progress

    $triggerType = operationTriggerType();
    if (startsWith($parityTuningAction,'recon')) {
    	$result = $parityTuningCfg['parityTuningRecon'];
    } else if (startsWith($parityTuningAction,'clear')) {
    	$result = $parityTuningCfg['parityTuningClear'];
    } else if (! startsWith($parityTuningAction,'check')) {
    	parityTuningLoggerTesting("ERROR: unrecognized action type $parityTuningAction");
    	$result = false;
    } else {
		switch ($triggerType) {
			case 'SCHEDULED':
					$result = $parityTuningCfg['parityTuningScheduled'];
					break;
			case 'AUTOMATIC':
					$result = $parityTuningCfg['parityTuningAutomatic'];
					break;
			case 'MANUAL':
					$result = $parityTuningCfg['parityTuningManual'];
					break;
			default:
					// Should not be possible to get here?
					parityTuningLoggerTesting("ERROR: unrecognized trigger type for $action");
					$result = false;
					break;
		}
	}
	parityTuningLoggerTesting("configuredAction()=$result ($parityTuningDescription)");
    return $result;
}
																																		
// Check if an array operation is currently in progress
// Returns true even if it is currently paused

//       ~~~~~~~~~~~~~~~~~~~~~~
function isArrayOperationActive() {
//       ~~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCLI;
	global $parityTuningActive;
	global $parityTuningPos;

	parityTuningLoggerTesting("isArrayOperationActive - parityTuningActive:$parityTuningActive, parityTuningPos:$parityTuningPos");
	if (file_exists(PARITY_TUNING_RESTART_FILE)) {
		parityTuningLoggerTesting('  restart pending so treat as array operation active');
	} else if (!$parityTuningActive) {
		parityTuningLoggerTesting(_('No action outstanding'));
		parityTuningLoggerTesting('isArrayOperationActive()=false');
		parityTuningProgressAnalyze();
		return false;
	} 
	parityTuningLoggerTesting('isArrayOperationActive()=true');
	return true;
}

// Determine if the current time is within a period specified for increments to be active

//       ~~~~~~~~~~~~~~
function isActivePeriod() {
//       ~~~~~~~~~~~~~~
	global $parityTuningCfg;
	global $parityTuningAction, $parityTuningActive;
	
	// If no array operation active or pending restart then no need to look further
	
	parityTuningLoggerTesting('Check if within increment active period');
	if (! isRunInIncrements($parityTuningAction)) {
		parityTuningLoggerTesting('Increments not being used for this operation so must be within Active period.');
		return 1;
	}
	parityTuningLoggerTesting("... Active=$parityTuningActive, Action=$parityTuningAction, Restart=".(file_exists(PARITY_TUNING_RESTART_FILE)?1:0).", Increment=".(file_exists(PARITY_TUNING_INCREMENT_FILE)?1:0));
	
	if (! $parityTuningActive) {
		$inPeriod = 0;
	} else if (splitByUnraid($parityTuningAction)) {
		$inPeriod = isUnraidPeriod();
	// Simpler check to replace time check that works with custom scheduling
	} else if (file_exists(PARITY_TUNING_INCREMENT_FILE)){
		$inPeriod = 1;
	// More complex check for other caseswith custom scheduling
	} else if ($parityTuningCfg['parityTuningFrequency'] == 1) {	// custom: its resume has not run, or its pause has
		$inPeriod = 0;
	} else {
		$weekly = $parityTuningCfg['parityTuningFrequency'] == 2;
		$minutes = $weekly ? 7 * 1440 : 1440;
		$time = function($day, $hour, $minute) use ($weekly) { return ($weekly ? $day * 1440 : 0) + $hour * 60 + $minute; };
		$resumeTime = $time($parityTuningCfg['parityTuningResumeDay'], $parityTuningCfg['parityTuningResumeHour'], $parityTuningCfg['parityTuningResumeMinute']);
		$pauseTime  = $time($parityTuningCfg['parityTuningPauseDay'], $parityTuningCfg['parityTuningPauseHour'], $parityTuningCfg['parityTuningPauseMinute']);
		$currentTime = $time(date('w'), date('H'), date('i'));
		parityTuningLoggerTesting(".. PauseTIme=$pauseTime, resumeTime=$resumeTime, currentTime=$currentTime");
		$inPeriod = (($currentTime - $resumeTime + $minutes) % $minutes) < (($pauseTime - $resumeTime + $minutes) % $minutes) ? 1 : 0;
	}
	parityTuningLoggerTesting("isActivePeriod()=$inPeriod");
	return $inPeriod;
}

// Whether a check that Unraid splits would run now: it resumes when Unraid's hours begin, on the days they do, pauses
// when they end, and otherwise stays as it was when the last progress record was written

function isUnraidPeriod() {
	global $dynamixCfg, $var;
	$parity = $dynamixCfg['parity'];
	$length = $parity['duration'] * 60;
	$elapsed = (date('H') * 60 + date('i') - unraidCheckStart()['time'] + 1440) % 1440;
	$days = intdiv(time() - date('s') - $elapsed * 60 - $var['sbSynced'], 86400);	// counted as Unraid does
	$weekly = $parity['mode'] != 2 && $parity['frequency'] == 7;	// a weekly schedule ignores the frequency
	if ($elapsed < $length && (!$weekly || $days % 7 == 0)) return 1;
	$ended = time() - date('s') - ($elapsed - $length + 1440) % 1440 * 60;
	return filemtime(PARITY_TUNING_PROGRESS_FILE) >= $ended + 60 ? 1 : 0;	// Unraid pauses it in the minute its hours end
}

// Determine if the given operation type is set to be run in run in increments.

//       ~~~~~~~~~~~~~~~~~
function isRunInIncrements($action) {
//       ~~~~~~~~~~~~~~~~~
	global $parityTuningCfg;

	if (splitByUnraid($action)) return 1;
	$trigger = operationTriggerType();
	$action = strtok($action,' ');
	switch (strtolower($action)) {
		case 'recon':	$ret = ($parityTuningCfg['parityTuningRecon'] === '1') ? 1 : 0;
						break;
		case 'clear':   $ret = ($parityTuningCfg['parityTuningClear'] === '1') ? 1 : 0;
						break;
		case 'check':   
						switch (strtoupper($trigger)) {
							case 'SCHEDULED': 
								$ret=($parityTuningCfg['parityTuningScheduled'] === '1') ? 1 : 0;
								break;
							case 'MANUAL':	  
								$ret=($parityTuningCfg['parityTuningManual'] === '1') ? 1 : 0;
								break;
							case 'AUTOMATIC': 
								$ret=($parityTuningCfg['parityTuningAutomatic'] === '1') ? 1 : 0;
								break;
							default:
								parityTuningLoggerTesting("Unexpected trigger: $trigger");
								$ret = 0;
								break;
						}
						break;
		default:
						parityTuningLoggerTesting("Unexpected action: $action");
						$ret = 0; 
						break;
	}
	parityTuningLoggerTesting("isRunInIncrements($action)=".$ret." (trigger type=$trigger)" );
	return $ret;
}

// Check if the operation type is being run in increments and if so if we are in that period.

//		 ~~~~~~~~~~~~~~~~~
function isIncrementActive($action) {
//		 ~~~~~~~~~~~~~~~~~
	parityTuningLoggerTesting("isIncrementActive($action)");
	if (!isRunInIncrements($action)) return 1;	// If no increments used always assume true
	return isActivePeriod();
}


// Whether any of these types of operation is set to use increments

function incrementsWanted($types) {
	global $parityTuningCfg;
	foreach ($types as $type) if ($parityTuningCfg["parityTuning$type"]) return true;
	return false;
}

// Tell the user, once each time it is switched on, that Unraid's own option replaces the increments set here for checks

function reportCumulative() {
	global $parityTuningCumulative;
	if (!$parityTuningCumulative || !incrementsWanted(['Scheduled', 'Manual', 'Automatic'])) {
		parityTuningDeleteFile(PARITY_TUNING_CUMULATIVE_FILE);
	} else if (!file_exists(PARITY_TUNING_CUMULATIVE_FILE)) {
		createMarkerFile(PARITY_TUNING_CUMULATIVE_FILE);
		sendNotification(_('Increments are left to Unraid'), cumulativeText(), 'warning');
	}
}

//       ~~~~~~~~~~~~~~~~~
function updateCronEntries() {
//       ~~~~~~~~~~~~~~~~~
	global $parityTuningCfg, $parityTuningActive;
	
	parityTuningLoggerTesting("Creating required cron entries");
	$lines = [];
	$lines[] = "# Generated schedules for " . PARITY_TUNING_PLUGIN . "\n";
	$valid = true;

//   TODO:  Think this can always be set as checks now made elsewhere as when to action
	// Handle pause/resume of any operation type that has been specified to use increments
	if (incrementsWanted(['Scheduled', 'Manual', 'Automatic', 'Clear', 'Recon'])) {
		$pausetime = '0';
		$resumetime = '0';
		switch ($parityTuningCfg['parityTuningFrequency']) {
			case 1: // custom
				$resumetime = $parityTuningCfg['parityTuningResumeCustom'];
				$pausetime  = $parityTuningCfg['parityTuningPauseCustom'];
				break;
			case 0: // daily
				$resumetime = $parityTuningCfg['parityTuningResumeMinute'] . ' '
							. $parityTuningCfg['parityTuningResumeHour'] . ' * * *';
				$pausetime  = $parityTuningCfg['parityTuningPauseMinute'] . ' '
							. $parityTuningCfg['parityTuningPauseHour'] . ' * * *';
				break;
			case 2: // weekly
				$resumetime = $parityTuningCfg['parityTuningResumeMinute'].' '
							. $parityTuningCfg['parityTuningResumeHour'].' * * '
							. $parityTuningCfg['parityTuningResumeDay'];
				$pausetime  = $parityTuningCfg['parityTuningPauseMinute'].' '
							. $parityTuningCfg['parityTuningPauseHour'].' * * '
							. $parityTuningCfg['parityTuningPauseDay'];
				break;
			default:  // Error?
				parityTuningLoggerDebug("Invalid frequency value: ".$parityTuningCfg['parityTuningFrequency']);
				break;
		}
		// Anything else could add entries of its own. No pause without a resume, but a resume without a pause: one can be paused now
		foreach (['resume' => $resumetime, 'pause' => $pausetime] as $action => $time) {
			$valid = $valid && preg_match('/' . PARITY_TUNING_CRON_TIME . '/D', $time);
			if ($valid) $lines[] = "$time " . PARITY_TUNING_PHP_FILE . " \"$action\" &> /dev/null\n";
		}
		if ($valid) {
			parityTuningLoggerDebug (sprintf(_('Created cron entry for scheduled pause and resume'),$pausetime,$resumetime));
		} else {
			parityTuningLogger(_('Pause and Resume times not valid'));
		}
	}

	
	// Decide on monitor frequency 

	if (parityTuningPartial()) {
		parityTuningLoggerTesting("Creating parity assistance cron entry");
		// Partial checks (default = 1 minute)
		$frequency=$parityTuningCfg['parityTuningMonitorPartial'];
	} else {
		if ($parityTuningActive) {
			// Array operation already active (default = 6 minutes)
			$frequency=$parityTuningCfg['parityTuningMonitorBusy'];
		} else if ($parityTuningCfg['parityTuningHeat'] 
				|| $parityTuningCfg['parityTuningHeatShutdown']) {
			// check temperatures (default = 7 minutes)
			$frequency=$parityTuningCfg['parityTuningMonitorHeat'];
		} else {
			// Default if not monitoring more frequently for other 
			// reasons (default = 17 minutes)
			$frequency=$parityTuningCfg['parityTuningMonitorDefault'];
		}
	}
	parityTuningLoggerDebug (sprintf(_('Created cron entry for %s interval monitoring'), $frequency.' '._('minute')));
	$lines[] = '*/' . (int)$frequency . ' * * * * ' . PARITY_TUNING_PHP_FILE . ' "monitor" &>/dev/null' . "\n\n";
	file_put_contents(PARITY_TUNING_CRON_FILE, $lines);
	parityTuningLoggerDebug(sprintf(_('Updated cron settings are in %s'),PARITY_TUNING_CRON_FILE));
	// Activate any changes
	exec("/usr/local/sbin/update_cron");
	return $valid;
}

// The minutes between two runs of the monitor, 0 if there is no entry for it

function monitorInterval() {
	return preg_match('~^\*/(\d+) .*"monitor"~m', (string)@file_get_contents(PARITY_TUNING_CRON_FILE), $entry) ? (int)$entry[1] : 0;
}

function secondsToNextMonitor() {
	$interval = monitorInterval();
	if (!$interval) return 0;
	list($minute, $second) = explode(' ', date('i s'));
	return (min(60, $minute - $minute % $interval + $interval) - $minute) * 60 - $second;	// cron starts again at each full hour
}

// Whether the operation may be over before the next monitor (twice as fast as now, to be safe)

function endIsNear() {
	global $var, $parityTuningActive, $parityTuningPaused, $parityTuningPos, $parityTuningSize;
	if (!$parityTuningActive || $parityTuningPaused || parityTuningPartial()) return false;
	$speed = (int)($var['mdResyncDb'] ?? 0) / max(1, (int)($var['mdResyncDt'] ?? 0));
	return $parityTuningSize - $parityTuningPos <= 2 * secondsToNextMonitor() * $speed;
}

// Unraid looks every minute for an operation that is over, and its notification only has the time of the last run.
// So see the end before Unraid does, and send the plugin's own instead

function waitForEnd() {
	global $var, $parityTuningStarted, $parityTuningActive, $parityTuningCfg, $dynamixCfg;
	for ($wait = secondsToNextMonitor(); $wait > 0; $wait--) {
		sleep(1);
		$now = @parse_ini_file(PARITY_TUNING_EMHTTP_VAR_FILE);
		if (($now['mdResync'] ?? 1) == 0) break;
	}
	loadVars();
	$parityTuningCfg = parse_plugin_cfg(PARITY_TUNING_PLUGIN);	// Apply may have been clicked meanwhile
	$dynamixCfg = parse_plugin_cfg('dynamix', true);
	// A pause, a cancel, a stop of the array and a restart are handled elsewhere
	if (!$parityTuningStarted || $parityTuningActive || $var['sbSyncExit'] != 0 || file_exists(PARITY_TUNING_RESTART_FILE)) return;
	parityTuningProgressAnalyze();
	parityTuningInactiveCleanup();
}

//Determine if mover currently active
// Returns:
//		True	Mover is currently running
//		False	Mover is not currently running
// Unraid's mover and the ones Mover Tuning runs in its place all keep their process id in this file

//		 ~~~~~~~~~~~~~~
function isMoverRunning() {
//		 ~~~~~~~~~~~~~~
	$pid = trim((string)@file_get_contents('/var/run/mover.pid'));
	// The file outlives a mover that was killed, and its number can then belong to something else
	return ctype_digit($pid) && strpos((string)@file_get_contents("/proc/$pid/cmdline"), 'mover') !== false ? 1 : 0;
}

// Determine if CA Backup or appdata Backup currently active

// Returns:
//		True	Backup task is currently running
//		False	Backup task is not currently running

//		 ~~~~~~~~~~~~~~~
function isBackupRunning() {
//		 ~~~~~~~~~~~~~~~
	$ret = (file_exists('/tmp/appdata.backup/running')
		  ||file_exists('/tmp/ca.backup2/tempFiles/backupInProgress')
		  ||file_exists('/tmp/ca.backup2/tempFiles/restoreInProgress'));
	return ($ret ? 1 : 0);
}

// Function that handles pause/resume around mover or a backup being active.
// Returns:
//		0	No such task running that the array operation should be paused for
//		1	Such a task is running, so the array operation is now paused

//		 ~~~~~~~~~~~~~~~~~~~~~
function backGroundTaskRunning() {
//		 ~~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCfg;
	global $parityTuningPaused, $parityTuningAction, $parityTuningActive;

	$tasks = [['parityTuningMover', _('Mover running'), _('Mover no longer running'), PARITY_TUNING_MOVER_FILE, isMoverRunning()],
			  ['parityTuningBackup', _('CA Backup or Restore running'), _('CA Backup or Restore no longer running'), PARITY_TUNING_BACKUP_FILE, isBackupRunning()]];
	$pauseFor = null;
	$news = [];
	foreach ($tasks as list($setting, $started, $ended, $marker, $running)) {
		if ($running && $parityTuningActive) {
			if ($parityTuningCfg[$setting]) $pauseFor = $started;
			if (!file_exists($marker)) {
				createMarkerFile($marker);
				$news[] = $started;
			}
		} else if (!$running && parityTuningDeleteFile($marker) && $parityTuningActive) {
			$news[] = $ended;
		}
	}

	// With these notifications on, the one sent below says what was done, so pause and resume send none of their own
	$notify = $parityTuningCfg['parityTuningBackground'];
	$done = '';
	if ($pauseFor && !$parityTuningPaused) {
		parityTuningPause($pauseFor, !$notify);
		createMarkerFile(PARITY_TUNING_WAITING_FILE);
		if (!$news) $news[] = $pauseFor;	// resumed by hand while the task runs
		$done = ': ' . _('Paused');
	} else if (!$pauseFor && parityTuningDeleteFile(PARITY_TUNING_WAITING_FILE) && $parityTuningPaused) {
		if (!$news) $news[] = _('No longer set to pause for mover or a backup');
		if (isIncrementActive($parityTuningAction)) {
			parityTuningResume(!$notify);
			$done = ': ' . _('Resumed');
		} else {
			$done = ': ' . _('Array operation not resumed - outside increment window');
		}
	}
	$msg = implode(', ', $news) . $done;
	if ($notify && $msg && ($done || !$parityTuningPaused)) sendNotificationWithCompletion($msg);
	parityTuningLoggerTesting('backGroundTaskRunning: pause for=' . ($pauseFor ?? 'nothing') . ", $msg");
	return $pauseFor ? 1 : 0;
}

// Whether the operation has been paused or resumed without a progress record

function pauseNotRecorded() {
	global $parityTuningPaused;
	$records = file(PARITY_TUNING_PROGRESS_FILE);
	return startsWith(end($records), 'PAUSE') != $parityTuningPaused;
}

//		 ~~~~~~~~~~~~~~~~~
function parityTuningPause($reason, $notifyFlag) {
//		 ~~~~~~~~~~~~~~~~~

	// TODO: could add consistency check that array is not already paused?
	
	global $parityTuningErrors;
	parityTuningLoggerTesting("parityTuningPause($reason, $notifyFlag?'true':'false''), Errors so far: $parityTuningErrors");
	exec('/usr/local/sbin/mdcmd "nocheck" "PAUSE"');
	loadVars(5);
	parityTuningProgressWrite('PAUSE');
	if ($notifyFlag) {
		sendArrayNotification( _('Paused').': '.ucwords($reason),errorCount() == 0 ? 'normal' : 'warning');
		suppressMonitorNotification();
	}
}

//		 ~~~~~~~~~~~~~~~~~~
function parityTuningResume($notifyFlag) {
//		 ~~~~~~~~~~~~~~~~~~

	// TODO: Add consistency check that the array is actually paused
	
	global $parityTuningErrors;
	parityTuningLoggerTesting("parityTuningResume($notifyFlag?'true':'false'), Errors so far: $parityTuningErrors");
	
	exec('/usr/local/sbin/mdcmd "check" "resume"');
	loadVars(5);
	parityTuningProgressWrite('RESUME');
	parityTuningDeleteFile(PARITY_TUNING_WAITING_FILE);
	if ($notifyFlag) {
		sendArrayNotification(_('Resumed'),errorCount() == 0 ? 'normal' : 'warning');
		suppressMonitorNotification();
	}
}

// Unraid can take a while to start or cancel an array operation, so look again for up to half a minute

//		 ~~~~~~~~~~~~~~~~
function waitForOperation($active) {
//		 ~~~~~~~~~~~~~~~~
	global $parityTuningActive;
	for ($i = 0; $i < 6; $i++) {
		loadVars(5);
		if ($parityTuningActive == $active) return;
	}
}

//	Shut the server down after an array operation, if that was asked for
//  (as a safety check make sure option has not been uinset).

//		 ~~~~~~~~~~~~~~~~~~~~	
function parityTuningShutdown($msg) {
//		 ~~~~~~~~~~~~~~~~~~~~
	global $parityTuningCfg;
	parityTuningInactiveCleanup();
	if ($parityTuningCfg['parityTuningShutdown']) {
		powerOff (_('Array shutdown'), $msg);
	} else {
		sendNotification (_('Shutdown aborted'), $msg, 'alert');
	}
}

function powerOff($title, $msg) {
	global $parityTuningTesting;
	sendNotification ($title, $msg, 'alert');
	sleep (30);	// add a delay for notification to be actioned
	parityTuningLogger (_('Starting Shutdown'));
	if ($parityTuningTesting) {
		parityTuningLoggerTesting (_('Shutdown not actioned as running in TESTING mode'));
	} else {
		exec('/sbin/shutdown -h -P now');
	}
}

// Whether this drive is one that the operation was paused for

function pausedForHeatOf($name) {
	return file_exists(PARITY_TUNING_HOT_FILE) && strpos(' ' . listDrives(), " $name(") !== false;
}

function isArrayDrive($name) {
	return startsWith($name, 'parity') || startsWith($name, 'disk');
}

// The [warning, critical] temperatures Unraid uses for a drive: its own, those built into an NVMe, then the display settings. 0 = no limit

function driveLimits($drive, $display) {
	$nvme = (($drive['transport'] ?? '') == 'nvme' && function_exists('get_nvme_info')) ? get_nvme_info($drive['device'], 'temp') : null;
	$ssd = ($drive['rotational'] ?? 1) == 0;
	$limits = [];
	foreach (['hot', 'max'] as $i => $limit) {
		$limits[$i] = 0;
		foreach ([$drive[$limit . 'Temp'] ?? '', $nvme[$i] ?? '', $ssd ? ($display[$limit . 'ssd'] ?? '') : '', $display[$limit] ?? ''] as $value) {
			if (is_numeric($value) && $value >= 0) {
				$limits[$i] = $value;
				break;
			}
		}
	}
	return $limits;
}

// Array drives at or above the shutdown temperature

function criticalDrives($disks, $display) {
	global $parityTuningCfg;
	$critical = [];
	foreach ($disks as $drive) {
		if (!isArrayDrive($drive['name']) || startsWith($drive['status'], 'DISK_NP') || !is_numeric($drive['temp'])) continue;
		list(, $limit) = driveLimits($drive, $display);
		if ($limit > 0 && $drive['temp'] >= $limit - tempMargin('parityTuningHeatCritical')) $critical[$drive['name']] = $drive['temp'];
	}
	return $critical;
}

// Check the stored disk information against the current assignments

function disksChanged() {
	$disksCurrent = parse_ini_file (PARITY_TUNING_EMHTTP_DISKS_FILE, true);
	$disksOld     = parse_ini_file (PARITY_TUNING_DISKS_FILE, true);
	$ret = false;
	foreach ($disksCurrent as $drive) {
		$name=$drive['name'];
		if (isArrayDrive($name)
		&& (($disksCurrent[$name]['id']     != $disksOld[$name]['id'])
		||  ($disksCurrent[$name]['status'] != $disksOld[$name]['status'])
		||  ($disksCurrent[$name]['size']   != $disksOld[$name]['size']))) {
			$ret = true;
			parityTuningLogger($name . ': ' . _('Changed'));
		}
	}
	if ($ret) parityTuningDeleteFile(PARITY_TUNING_AUTOMATIC_FILE);
	return $ret;
}
