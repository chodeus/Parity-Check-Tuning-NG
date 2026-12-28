#!/bin/bash
# Renders the shipped settings pages as Unraid does, and runs their scripts and handlers in node.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

# What the pages use of Unraid's own PHP. A translated text is marked ~like this~, a translated day name ~day like this~
webgui() {
  cat > "$root/usr/local/emhttp/webGui/include/Translations.php" <<'PHP'
<?php
function _($text, $do = -1) { return $do === 0 ? "~day $text~" : "~$text~"; }
function translate($key) { return true; }
function parse_plugin($name) {}
function mk_option($select, $value, $text) { return "<option value='$value'" . ($value == $select ? ' selected' : '') . ">$text</option>"; }
function mk_option_check($name, $value, $text) { return mk_option($name, $value, $text); }
function parse_text($text) {
  return preg_replace_callback('/_\((.+?)\)_/m', function($m) { return _($m[1]); },
    preg_replace(['/^:(.+_plug):$/m', '/^:end$/m'], ['<?if (translate("_$1")):?>', '<?endif;?>'], $text));
}
PHP
  cat > "$root/render.php" <<'PHP'
<?php
$docroot = $argv[1];
require "$docroot/webGui/include/Translations.php";
eval('?>' . parse_text(explode("---\n", file_get_contents('php://stdin'), 2)[1]));
PHP
  cat > "$root/browser.js" <<'JS'
// A page's fields, scripts and handlers, without a browser: node browser.js <html> <what to do>
const fs = require('fs'), vm = require('vm');
const html = fs.readFileSync(process.argv[2], 'utf8'), out = [], form = {elements: {}}, ids = {};
const attribute = (tag, name) => (tag.match(new RegExp(`\\b${name}\\s*=\\s*(["'])([^]*?)\\1`, 'i')) || [])[2];
for (const [, tag, options] of html.matchAll(/<select\b((?:"[^"]*"|'[^']*'|[^>])*)>([^]*?)<\/select>/gi)) {
  const values = [...options.matchAll(/<option value='(.*?)'( selected)?>/g)];
  let value = (values.find(v => v[2]) || values[0] || [, ''])[1];
  const field = {tag, style: {}, form, get value() { return value; }, set value(v) { value = values.some(o => o[1] === String(v)) ? String(v) : ''; }};
  form[attribute(tag, 'name')] = field;
}
for (const [, tag] of html.matchAll(/<input\b((?:"[^"]*"|'[^']*'|[^>])*)>/gi)) {
  let value = attribute(tag, 'value');
  const field = {tag, style: {}, form, get value() { return value; }, set value(v) { value = String(v); }};
  if (attribute(tag, 'id')) ids[attribute(tag, 'id')] = field;
  if (attribute(tag, 'name')) form[attribute(tag, 'name')] = field;
}
for (const [, id] of html.matchAll(/<(?:div|span)\b[^>]*\bid\s*=\s*"(\w+)"/gi)) ids[id] = {style: {}};
ids[html.match(/<form[^>]*\bid\s*=\s*"(\w+)"/i)[1]] = form;
const page = vm.createContext({console, setTimeout: () => out.push('reloads'), form,
  document: {getElementById: id => ids[id] || null}, window: {},
  $: f => typeof f === 'function' ? f() : {ready: r => r()},
  swal: d => out.push(['error', 'warning', 'info', 'success'].includes(d.type) ? `${d.type}: ${d.title} ${d.text}`.replace(/~/g, '') : 'no icon')});
page.window = page;
const run = (field, event) => vm.runInContext(`(function() { ${attribute(field.tag, event) || ''} })`, page).call(field);
Object.assign(page, {
  change(name, value) { form[name].value = value; run(form[name], 'onchange'); },
  apply() { out.push(ids.Apply.disabled || run(ids.Apply, 'onclick') === false ? 'not saved' : 'saved'); },
  say(...words) { out.push(words.join(' ')); }, ids});
for (const [, script] of html.matchAll(/<script\b[^>]*>([^]*?)<\/script>/gi)) vm.runInContext(script, page);
vm.runInContext(process.argv[3], page);
console.log(out.join('\n'));
JS
}
render() { moved < "$source/$1" | php -d disable_functions=_ -d short_open_tag=1 -d date.timezone=UTC "$root/render.php" "$root/usr/local/emhttp" > "$root/page.html" 2>&1; }
page() { render "$1"; node "$root/browser.js" "$root/page.html" "$2" 2>&1 | head -4; }
increments() { page Parity.check.tuning.page "$1"; }
problems() { page Parity.check.problems.page "$1"; }
same='error: Pause and Resume times? The Pause and Resume times cannot be identical.'
swapped='warning: Pause and Resume times? With these times array operations can run for more than half of the time.  Are you sure these are the right way around?'
custom='error: Error in custom entry A crontab entry should have 5 space-separated values defining the minutes, hour, day of the month, month, day of the week.  Click on the crontab link to get more details on valid formats.'

array; webgui
check "the settings load without a dialog and can be saved" "$(increments 'apply()')" "saved"
check "Unraid resets every setting on the page when Defaults is clicked" \
  "$(grep -o 'name *= *"parity[^"]*"' "$root/page.html" | cut -d'"' -f2 | sort -u | grep -vxf <(cut -d= -f1 "$source/default.cfg")) $(grep -c 'name="#default"' "$root/page.html")" " 1"
check "the days are translated as days" "$(grep -c '~day Monday~' "$root/page.html")" 2
for page in tuning problems; do
  render "Parity.check.$page.page"
  check "each dialog of the $page page is translated" "$(grep -E '^[[:space:]]*(swal\(\{title|title|text) ?:' "$root/page.html" | sed -E 's/~[^~]*~//g; s/^[^"]*"//' | grep '[A-Za-z]' | grep -v 'icon\|type')" ""
  check "and nothing on it fails in PHP" "$(grep -E '(Warning|Notice|Deprecated|Fatal error):' "$root/page.html")" ""
done
cat > "$root/keys.php" <<'PHP'
<?php  // What is left of a text once Unraid's _() has made its key of it, in brackets; that key is never trimmed
foreach (array_slice($argv, 1) as $file) {
  preg_match_all('/\b_\(\s*(?:\'([^\']*)\'|"([^"]*)")\s*\)/', file_get_contents($file), $found, PREG_SET_ORDER);
  foreach ($found as $text) {
    $key = preg_replace(['/\&amp;|[\?\{\}\|\&\~\!\[\]\(\)\/\\\\:\*^\.\"\']|<.+?\/?>/', '/  +/'], ['', ' '], trim(end($text)));
    if ($key !== trim($key)) echo "[$key]\n";
  }
}
PHP
check "Unraid can find the translation of every text" "$(php "$root/keys.php" "$source"/*.php "$source"/*.page)" ""
check "and none changes with what it is about" "$(grep -hE "[^a-z]_\((\"[^\"]*\\$|'[^']*' ?\.)" "$source"/*.php)" ""

hours 3 3
check "the same time every day is refused" "$(increments 'apply()')" "$same
not saved"
check "but not if nothing runs in increments" "$(increments 'change("parityTuningScheduled", "0"); apply()')" "saved"
setting parityTuningFrequency 2; setting parityTuningResumeDay 6; setting parityTuningPauseDay 0
check "Saturday to Sunday at the same time is a day" "$(increments 'change("parityTuningPauseMinute", "0"); apply()')" "saved"
check "and no time at all once increments are daily" "$(increments 'change("parityTuningFrequency", "0")')" "$same"
check "Saturday to Saturday is refused" "$(increments 'change("parityTuningPauseDay", "6"); apply()')" "$same
$same
not saved"
check "Saturday to Friday may be the wrong way around" "$(increments 'change("parityTuningPauseDay", "5"); apply()')" "$swapped
saved"
check "and so may 01:00 to 23:00" "$(increments 'change("parityTuningFrequency", "0"); form.parityTuningResumeHour.value = "1"; change("parityTuningPauseHour", "23")')" "$same
$swapped"

setting parityTuningFrequency 1
check "custom times are saved" "$(increments 'apply()')" "saved"
check "not the same one twice" "$(increments 'form.parityTuningPauseCustom.value = form.parityTuningResumeCustom.value; apply()')" "$same
not saved"
check "nor one that is not a crontab entry" "$(increments 'form.parityTuningPauseCustom.value = "0 7 * *"; apply()')" "$custom
not saved"
check "but it is once that is put right" "$(increments 'form.parityTuningPauseCustom.value = "0 7 * *"; apply(); form.parityTuningPauseCustom.value = "0 7 * * *"; apply()' | tail -1)" "saved"

check "with Unraid's notifications on, those of the plugin can be switched on" "$(increments 'change("parityTuningNotify", "1"); say(form.parityTuningNotify.value)')" 1
printf '[notify]\nsystem=""\n' > "$root/boot/config/plugins/dynamix/dynamix.cfg"
check "with those off it says so, and the option goes back to No" "$(increments 'change("parityTuningNotify", "1"); say(form.parityTuningNotify.value)')" \
  "info: Notifications not enabled Before you can set this option to Yes you must first have enabled system notifications.
0"
check "and says nothing when it is set to No" "$(increments 'change("parityTuningNotify", "0"); say(form.parityTuningNotify.value)')" 0

array; webgui; idle
check "a partial check can be started" "$(problems 'apply(); say(ids.Apply.disabled, form.parityProblemType.value)')" "saved
false sector"
check "one sector is enough" "$(problems 'form.parityProblemStartSector.value = "100"; apply()')" "saved"
check "an end before the start is refused" "$(problems 'form.parityProblemStartSector.value = "200"; apply()')" "error: End point too small The end point must not be before the start.
not saved"
check "as is one after the end of the disk" "$(problems 'form.parityProblemEndSector.value = "2000001"; apply()')" "error: End point too large The end point has been set to more than the size of the disk.
not saved"
invalid='error: Start or end point not valid Both points must be numbers without separators or signs.
not saved'
for typed in '' 7,000,000 900000abc 100.5 -5 '900 000'; do
  check "and an end of '$typed'" "$(problems "form.parityProblemEndSector.value = '$typed'; apply()")" "$invalid"
  check "or such a start" "$(problems "form.parityProblemStartSector.value = '$typed'; apply()")" "$invalid"
done
check "blanks around a sector are not saved" "$(problems 'form.parityProblemEndSector.value = " 900 "; apply(); say("[" + form.parityProblemEndSector.value + "]")')" "saved
[900]"
setting parityProblemType percent; setting parityProblemStartPercent 50.0; setting parityProblemEndPercent 60.0
check "the method is the one last used" "$(problems 'say(form.parityProblemType.value, ids.parityProblemSectorStart.style.display)')" "percent none"
check "percentages are those of the disk that is there now" "$(problems 'apply(); say(form.parityProblemStartSector.value, form.parityProblemEndSector.value)')" "saved
1000000 1200000"
check "a start between two tenths of a percent is rounded down, and an end up" "$(problems 'change("parityProblemStartPercent", "50.09"); change("parityProblemEndPercent", "59.91"); say(form.parityProblemStartPercent.value, form.parityProblemEndPercent.value)')" "50.0 60.0"
check "however near the next tenth it is" "$(problems 'change("parityProblemStartPercent", "50.0995"); change("parityProblemEndPercent", "59.9005"); say(form.parityProblemStartPercent.value, form.parityProblemEndPercent.value)')" "50.0 60.0"
check "a negative one is refused" "$(problems 'form.parityProblemStartPercent.value = "-50"; apply()')$(problems 'change("parityProblemStartPercent", "-50"); apply()' | tail -1)" "${invalid}not saved"
check "the same ones from sectors" "$(problems 'form.parityProblemType.value = "sector"; change("parityProblemEndSector", "1198100"); change("parityProblemStartSector", "1001900"); say(form.parityProblemStartPercent.value, form.parityProblemEndPercent.value)')" "50.0 60.0"
check "and whole tenths stay, up to both ends of the disk" "$(problems 'change("parityProblemStartPercent", "0"); change("parityProblemEndPercent", "100"); say(form.parityProblemStartPercent.value, form.parityProblemEndPercent.value); change("parityProblemStartPercent", "16.1"); change("parityProblemEndPercent", "32.3"); say(form.parityProblemStartPercent.value, form.parityProblemEndPercent.value)')" "0.0 100.0
16.1 32.3"
check "and have to be numbers too" "$(problems 'form.parityProblemEndPercent.value = ""; apply()')" "$invalid"
check "one that is not is emptied" "$(problems 'change("parityProblemEndPercent", "half"); say("[" + form.parityProblemEndPercent.value + "]")' | tail -1)" "[]"
check "and so is the percentage of such a sector" "$(problems 'form.parityProblemType.value = "sector"; change("parityProblemEndSector", "7,000"); say(form.parityProblemEndSector.value, "[" + form.parityProblemEndPercent.value + "]")' | tail -1)" "7,000 []"
var 1000 500000 0
check "none can be started during a check" "$(problems 'say(ids.Apply.disabled)')" "reloads
true"
idle
touch "$flash/parity.check.tuning.restart"
check "nor while one still has to continue" "$(problems 'say(ids.Apply.disabled)')$(grep -o '~Restart pending~' "$root/page.html")" "reloads
true~Restart pending~"
rm "$flash/parity.check.tuning.restart"
sed -i.b 's/STARTED/STOPPED/' "$root/var/local/emhttp/var.ini"
check "nor while the array is stopped" "$(problems 'say(ids.Apply.disabled)')" "reloads
true"
var 0 0 0
sed -i.b 's/^mdResyncSize=.*/mdResyncSize="0"/' "$root/var/local/emhttp/var.ini"
disk parity status DISK_NP_DSBL
check "nor without a parity disk, which is no reason for a dialog" "$(problems 'say(ids.Apply.disabled)')" true
exit "$failed"
