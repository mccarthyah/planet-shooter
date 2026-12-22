/* Planet Shooter - web page behaviour that the game itself cannot provide.
 *
 * Three jobs:
 *   1. the page must never scroll, rubber-band, zoom or select text while the
 *      player is dragging a thumb across the canvas;
 *   2. the canvas always keeps the keyboard focus, so arrow keys / WASD keep
 *      working after clicking anywhere on the page;
 *   3. the page always runs the newest build. Every deployment writes a
 *      build.json next to the game and gives the game pack a new file name, so
 *      the browser cannot serve a cached, outdated copy. If a newer build is
 *      published while this page is open, it reloads itself once, on the next
 *      time the tab becomes visible.
 *
 * "__BUILD_ID__" is replaced with the commit sha by the build (see
 * tools/stamp_web_build.py). Nothing here may throw: an exception in this file
 * must never stop the engine from booting.
 */
(function () {
	"use strict";

	var BUILD = "__BUILD_ID__";
	var STORAGE_KEY = "planet-shooter-build";
	var VIEWPORT_CONTENT =
		"width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover";

	function swallow(event) {
		if (event.cancelable) {
			event.preventDefault();
		}
	}

	// --- 1. no scrolling, zooming or selecting ------------------------------

	function lockPage() {
		// Double tap zoom, long press callout, drag to select, drag to save.
		document.addEventListener("contextmenu", swallow, { passive: false });
		document.addEventListener("selectstart", swallow, { passive: false });
		document.addEventListener("dragstart", swallow, { passive: false });
		document.addEventListener("gesturestart", swallow, { passive: false });
		document.addEventListener("gesturechange", swallow, { passive: false });

		// iOS Safari still rubber-bands the whole page unless touchmove itself is
		// cancelled. This only cancels the browser's default action - the events
		// still reach Godot's canvas listeners, which is what drives the game.
		document.addEventListener(
			"touchmove",
			function (event) {
				if (event.cancelable) {
					event.preventDefault();
				}
			},
			{ passive: false }
		);

		// Belt and braces: if anything manages to scroll us, snap back.
		var resetScroll = function () {
			if (window.scrollX !== 0 || window.scrollY !== 0) {
				window.scrollTo(0, 0);
			}
		};
		window.addEventListener("scroll", resetScroll, { passive: true });
		window.addEventListener("orientationchange", function () {
			window.setTimeout(resetScroll, 250);
		});

		var meta = document.querySelector('meta[name="viewport"]');
		if (!meta) {
			meta = document.createElement("meta");
			meta.setAttribute("name", "viewport");
			document.head.appendChild(meta);
		}
		meta.setAttribute("content", VIEWPORT_CONTENT);
	}

	// --- 2. keep the canvas focused -----------------------------------------

	function canvasElement() {
		return document.querySelector("canvas");
	}

	function focusCanvas() {
		var canvas = canvasElement();
		if (!canvas) {
			return;
		}
		if (!canvas.hasAttribute("tabindex")) {
			canvas.setAttribute("tabindex", "0");
		}
		try {
			canvas.focus({ preventScroll: true });
		} catch (error) {
			canvas.focus();
		}
	}

	function lockFocus() {
		document.addEventListener(
			"pointerdown",
			function () {
				focusCanvas();
			},
			{ passive: true }
		);
		document.addEventListener(
			"touchstart",
			function () {
				focusCanvas();
			},
			{ passive: true }
		);
		window.addEventListener("focus", focusCanvas, { passive: true });
	}

	// --- 3. always run the newest build -------------------------------------

	function storedBuild() {
		try {
			return window.sessionStorage.getItem(STORAGE_KEY);
		} catch (error) {
			return null;
		}
	}

	function storeBuild(build) {
		try {
			window.sessionStorage.setItem(STORAGE_KEY, build);
		} catch (error) {
			/* private mode: the reload guard just stops working */
		}
	}

	function versionedUrl(build) {
		return window.location.pathname + "?b=" + encodeURIComponent(build);
	}

	function fetchPublishedBuild() {
		if (!window.fetch) {
			return Promise.resolve(null);
		}
		// A unique query string keeps the browser (and any CDN in front of it)
		// from answering out of its cache.
		return window
			.fetch("build.json?t=" + Date.now(), { cache: "no-store" })
			.then(function (response) {
				if (!response.ok) {
					return null;
				}
				return response.json();
			})
			.then(function (data) {
				return data && typeof data.build === "string" ? data.build : null;
			})
			.catch(function () {
				return null;
			});
	}

	var checking = false;

	function ensureNewestBuild() {
		if (checking || !BUILD || BUILD.indexOf("__BUILD") === 0) {
			return;
		}
		checking = true;
		fetchPublishedBuild().then(function (published) {
			checking = false;
			if (!published || published === BUILD) {
				// Running the current build: drop any stale reload marker.
				storeBuild(published || BUILD);
				if (window.location.search.indexOf("b=") !== -1 && window.history && window.history.replaceState) {
					window.history.replaceState(null, "", window.location.pathname);
				}
				return;
			}
			if (storedBuild() === published) {
				// We already tried to reload into this build and the browser handed
				// us the same old page again. Do not loop.
				return;
			}
			storeBuild(published);
			window.location.replace(versionedUrl(published));
		});
	}

	function watchForNewBuilds() {
		ensureNewestBuild();
		document.addEventListener("visibilitychange", function () {
			if (document.visibilityState === "visible") {
				ensureNewestBuild();
			}
		});
		window.addEventListener("pageshow", function () {
			ensureNewestBuild();
		});
		window.addEventListener("online", ensureNewestBuild);
	}

	function start() {
		try {
			lockPage();
		} catch (error) {
			/* never break the boot */
		}
		try {
			lockFocus();
		} catch (error) {
			/* never break the boot */
		}
		try {
			watchForNewBuilds();
		} catch (error) {
			/* never break the boot */
		}
	}

	if (document.readyState === "loading") {
		document.addEventListener("DOMContentLoaded", start, { once: true });
	} else {
		start();
	}
})();
