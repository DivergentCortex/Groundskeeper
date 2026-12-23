(function () {
    'use strict';

    var boxes = Array.prototype.slice.call(document.querySelectorAll('input.pick'));
    var forceBox = document.getElementById('force');
    var command = document.getElementById('command');
    var selected = document.getElementById('selected');
    var copyButton = document.getElementById('copy');
    var allBox = document.getElementById('pickall');
    var units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];

    function sizeText(bytes) {
        var value = Number(bytes) || 0;
        var step = 0;
        while (value >= 1024 && step < units.length - 1) { value = value / 1024; step++; }
        return (step === 0 ? String(value) : value.toFixed(1)) + units[step];
    }

    function quote(text) {
        return "'" + String(text).replace(/'/g, "''") + "'";
    }

    function refresh() {
        var ids = [];
        var bytes = 0;
        boxes.forEach(function (box) {
            if (box.checked) {
                ids.push(quote(box.getAttribute('data-id')));
                bytes += Number(box.getAttribute('data-bytes')) || 0;
            }
        });
        if (ids.length === 0) {
            command.textContent = '';
            selected.textContent = 'nothing ticked';
        } else {
            var text = 'Invoke-Groundskeeper -Apply -ItemId ' + ids.join(',');
            if (forceBox && forceBox.checked) { text += ' -Force'; }
            command.textContent = text;
            selected.textContent = ids.length + ' place(s), ' + sizeText(bytes);
        }
        if (allBox) {
            allBox.checked = boxes.length > 0 && boxes.every(function (box) { return box.checked; });
        }
    }

    function copyText(text) {
        if (navigator.clipboard && navigator.clipboard.writeText) {
            return navigator.clipboard.writeText(text);
        }
        return new Promise(function (resolve, reject) {
            var area = document.createElement('textarea');
            area.value = text;
            area.setAttribute('readonly', '');
            area.style.position = 'fixed';
            area.style.opacity = '0';
            document.body.appendChild(area);
            area.select();
            var done = false;
            try { done = document.execCommand('copy'); } catch (err) { done = false; }
            document.body.removeChild(area);
            if (done) { resolve(); } else { reject(new Error('copy refused')); }
        });
    }

    boxes.forEach(function (box) { box.addEventListener('change', refresh); });
    if (forceBox) { forceBox.addEventListener('change', refresh); }
    if (allBox) {
        allBox.addEventListener('change', function () {
            boxes.forEach(function (box) { box.checked = allBox.checked; });
            refresh();
        });
    }
    if (copyButton) {
        copyButton.addEventListener('click', function () {
            var text = command.textContent;
            if (!text) { return; }
            copyText(text).then(function () {
                copyButton.textContent = 'Copied';
            }, function () {
                copyButton.textContent = 'Select and copy by hand';
            });
            window.setTimeout(function () { copyButton.textContent = 'Copy'; }, 2000);
        });
    }

    function openTo(target) {
        var node = target.parentElement;
        while (node) {
            if (node.tagName === 'DETAILS') { node.open = true; }
            node = node.parentElement;
        }
        target.scrollIntoView({ block: 'center' });
        target.classList.add('flash');
        window.setTimeout(function () { target.classList.remove('flash'); }, 1600);
    }

    Array.prototype.forEach.call(document.querySelectorAll('a.tile'), function (tile) {
        tile.addEventListener('click', function (event) {
            var id = (tile.getAttribute('href') || '').replace('#', '');
            var target = id ? document.getElementById(id) : null;
            if (target) { event.preventDefault(); openTo(target); }
        });
    });

    function setAll(state) {
        Array.prototype.forEach.call(document.querySelectorAll('#tree details'), function (node) { node.open = state; });
    }
    var expand = document.getElementById('expand');
    var collapse = document.getElementById('collapse');
    if (expand) { expand.addEventListener('click', function () { setAll(true); }); }
    if (collapse) { collapse.addEventListener('click', function () { setAll(false); }); }

    function startLive() {
        var base = window.location.pathname.replace(/[^\/]*$/, '');
        var cleanButton = document.getElementById('clean');
        var finishButton = document.getElementById('finish');
        var confirmBox = document.getElementById('confirm');
        var confirmText = document.getElementById('confirmText');
        var confirmList = document.getElementById('confirmList');
        var confirmYes = document.getElementById('confirmYes');
        var confirmNo = document.getElementById('confirmNo');
        var result = document.getElementById('result');
        var planned = [];
        var ended = false;

        function send(name, body) {
            return window.fetch(base + name, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(body || {}),
                cache: 'no-store',
                credentials: 'omit'
            }).then(function (response) {
                return response.json().then(function (data) {
                    if (!response.ok) { throw new Error(data && data.reason ? data.reason : 'refused'); }
                    return data;
                });
            });
        }

        function say(text) { result.textContent = text; }

        function ticked() {
            return boxes.filter(function (box) { return box.checked; }).map(function (box) { return box.getAttribute('data-id'); });
        }

        function hideConfirm() {
            confirmBox.hidden = true;
            while (confirmList.firstChild) { confirmList.removeChild(confirmList.firstChild); }
            planned = [];
        }

        function lockPage() {
            ended = true;
            [cleanButton, finishButton, confirmYes, confirmNo].forEach(function (button) { button.disabled = true; });
        }

        cleanButton.addEventListener('click', function () {
            var ids = ticked();
            hideConfirm();
            if (ids.length === 0) { say('Nothing is ticked.'); return; }
            say('Checking the ticked places...');
            send('plan', { ids: ids }).then(function (plan) {
                var lines = [];
                plan.refused.forEach(function (item) { lines.push('Not cleaned: ' + item.id + ' (' + item.reason + ')'); });
                if (plan.items.length === 0) { say(lines.length ? lines.join(' ') : 'Nothing can be cleaned.'); return; }
                planned = plan.items.map(function (item) { return item.id; });
                plan.items.forEach(function (item) {
                    var row = document.createElement('li');
                    row.textContent = item.name + ' (' + item.sizeText + ')';
                    confirmList.appendChild(row);
                });
                confirmText.textContent = 'Empty ' + plan.items.length + ' place(s), about ' + plan.totalText + ' in all?';
                confirmBox.hidden = false;
                say(lines.join(' '));
            }, function (err) { say('The check failed: ' + err.message); });
        });

        confirmNo.addEventListener('click', function () { hideConfirm(); say('Cancelled. Nothing was changed.'); });

        confirmYes.addEventListener('click', function () {
            var ids = planned.slice();
            hideConfirm();
            if (ids.length === 0) { return; }
            say('Cleaning...');
            send('clean', { ids: ids }).then(function (done) {
                var lines = done.results.map(function (item) {
                    var state = item.skipped ? 'skipped (' + item.reason + ')' : 'freed ' + item.freedText;
                    return item.name + ': ' + state;
                });
                say(lines.join('; ') + '. Freed ' + done.freedText + ' in all. Reload the page to see the new sizes.');
                boxes.forEach(function (box) { box.checked = false; });
                refresh();
            }, function (err) { say('The clean failed: ' + err.message); });
        });

        finishButton.addEventListener('click', function () {
            hideConfirm();
            send('close', {}).then(function () {
                lockPage();
                say('Finished. The local server has stopped; you can close this tab.');
            }, function (err) { say('Could not close: ' + err.message); });
        });

        window.setInterval(function () {
            if (ended) { return; }
            send('ping', {}).then(function () {}, function () {
                lockPage();
                say('The local server has stopped; you can close this tab.');
            });
        }, 5000);
    }

    if (document.querySelector('meta[name="keeper-live"]')) { startLive(); }

    refresh();
}());
