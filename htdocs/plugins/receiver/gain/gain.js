(function() {
    function getControlsSectionEl() {
        // Controls divider exists in index.html as:
        // <div id="openwebrx-section-controls" class="openwebrx-section-divider" ...>Controls</div>
        // The content is the next sibling <div class="openwebrx-section"> ... </div>
        var divider = document.getElementById('openwebrx-section-controls');
        if (!divider) return null;

        var el = divider.nextElementSibling;
        if (!el) return null;

        // Sanity check: the sibling should be the content container
        if (!el.classList || !el.classList.contains('openwebrx-section')) return null;

        return el;
    }

    function getMagicKeyFromHash() {
        // URL fragment may contain #key=... (possibly among other keys)
        try {
            if (!window.location || !window.location.hash) return null;
            var hash = window.location.hash; // includes leading '#'
            var m = hash.match(/(?:^#|[&#])key=([^&]+)/);
            if (!m || !m[1]) return null;
            return decodeURIComponent(m[1]);
        } catch (e) {
            return null;
        }
    }

    function sendGain(val) {
        // Preferred (if exists): call built-in function
        if (typeof set_rf_gain === 'function') {
            set_rf_gain(val);
            return;
        }

        // Otherwise: send JSON message over the existing receiver websocket
        if (window.ws && ws.readyState === WebSocket.OPEN) {
            var key = getMagicKeyFromHash();

            var msg = {
                type: "setgain",
                params: {
                    rf_gain: val
                }
            };

            if (key) {
                msg.params.key = key;
            }

            ws.send(JSON.stringify(msg));
        }
    }

    function addGainControlLine() {
        var panel = document.getElementById('openwebrx-panel-receiver');
        if (!panel) return;

        // Avoid duplicates
        if (document.getElementById('openwebrx-rf-gain-line')) return;

        var controlsSection = getControlsSectionEl();
        if (!controlsSection) return;

        // Create a native-looking control line
        var line = document.createElement('div');
        line.id = 'openwebrx-rf-gain-line';
        line.className = 'openwebrx-panel-line';

        // Simple button-like label on the left (matches other slider lines)
        var label = document.createElement('div');
        label.className = 'openwebrx-button openwebrx-slider-button';
        label.title = 'RF Gain';
        label.textContent = 'G';

        // Slider with native class
        var slider = document.createElement('input');
        slider.type = 'range';
        slider.id = 'openwebrx-rf-gain-slider';
        slider.className = 'openwebrx-panel-slider';
        slider.title = 'RF Gain';
        slider.min = '0';
        slider.max = '49';
        slider.step = '1';
        slider.value = '0';

        // AUTO toggle button (matches other slider-button controls)
        var autoBtn = document.createElement('div');
        autoBtn.className = 'openwebrx-button openwebrx-slider-button';
        autoBtn.title = 'RF Gain: AUTO off';
        autoBtn.id = 'openwebrx-rf-gain-auto';
        autoBtn.textContent = 'A';

        // Value display on the right, using the same button class for consistent look
        var valueBox = document.createElement('div');
        valueBox.className = 'openwebrx-button openwebrx-slider-button';
        valueBox.title = 'RF Gain (dB)';
        valueBox.id = 'openwebrx-rf-gain-value';
        valueBox.textContent = '--';

        line.appendChild(label);
        line.appendChild(slider);
        line.appendChild(autoBtn);
        line.appendChild(valueBox);

        // Insert near squelch (after the squelch line if present), else append at end of Controls section
        var squelchSlider = controlsSection.querySelector('input.openwebrx-squelch-slider');
        if (squelchSlider && squelchSlider.parentElement && squelchSlider.parentElement.classList.contains('openwebrx-panel-line')) {
            var squelchLine = squelchSlider.parentElement;
            squelchLine.insertAdjacentElement('afterend', line);
        } else {
            controlsSection.appendChild(line);
        }

        // Wire behavior
        var autoEnabled = false;

        function setAutoEnabled(on, send) {
            autoEnabled = !!on;

            if (autoEnabled) {
                slider.disabled = true;
                valueBox.textContent = 'AUTO';
                autoBtn.title = 'RF Gain: AUTO on (click to disable)';
                if (send) sendGain("auto");
            } else {
                slider.disabled = false;
                autoBtn.title = 'RF Gain: AUTO off (click to enable)';
                var val = parseInt(slider.value, 10);
                if (!isNaN(val)) {
                    valueBox.textContent = String(val);
                    if (send) sendGain(val);
                }
            }
        }

        // Clicking the AUTO button toggles mode
        autoBtn.addEventListener('click', function(e) {
            e.preventDefault();
            e.stopPropagation();
            setAutoEnabled(!autoEnabled, true);
        });

        // Moving the slider forces manual mode and sends numeric gain
        slider.addEventListener('input', function() {
            var val = parseInt(slider.value, 10);
            if (isNaN(val)) return;

            if (autoEnabled) {
                // User interaction implies manual override
                setAutoEnabled(false, false);
            }

            valueBox.textContent = String(val);
            sendGain(val);
        });
    }

    // Try a few times in case the panel is built after plugins load
    var tries = 0;
    var timer = setInterval(function() {
        tries += 1;
        addGainControlLine();
        if (document.getElementById('openwebrx-rf-gain-line') || tries >= 20) {
            clearInterval(timer);
        }
    }, 250);
})();

