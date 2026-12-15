(() => {
  const container = document.getElementById("farm-map");
  const leaflet = window.L;
  if (!container || !leaflet) return;

  const points = JSON.parse(document.getElementById("farm-points").textContent);
  const styles = getComputedStyle(container);
  const forest = styles.getPropertyValue("--forest").trim();
  const harvest = styles.getPropertyValue("--harvest").trim();

  function farmPopup(point) {
    const popup = document.createElement("div");
    popup.className = "farm-map-popup";
    const link = document.createElement("a");
    link.href = point.admin_url;
    link.textContent = point.name;
    popup.append(link);

    function addLine(text) {
      const line = document.createElement("div");
      line.textContent = text;
      popup.append(line);
      return line;
    }
    addLine(point.operator || "No operator");
    if (point.area !== null) addLine(`${Number(point.area)} ha`);
    const crop = addLine(point.crop ? `${point.crop}, harvest ${new Date(`${point.harvest_date}T00:00:00`).toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" })}` : "Nothing growing");
    if (point.harvest_soon) crop.className = "farm-map-harvest-soon";
    const accuracy = point.accuracy === null ? "Accuracy not recorded" : `Location ±${point.accuracy} m`;
    addLine(accuracy + (point.trusted ? "" : " (low accuracy)"));
    return popup;
  }

  // On touch screens one finger scrolls the page and two fingers move the map, so the map can't trap a scroll.
  const touch = window.matchMedia("(pointer: coarse)").matches;
  // zoomSnap 0 lets a touchpad pinch zoom smoothly instead of in whole steps.
  const map = leaflet.map(container, { scrollWheelZoom: false, dragging: !touch, zoomSnap: 0, zoomDelta: 1 });
  leaflet.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
    maxZoom: 19,
    // Django sends Referrer-Policy: same-origin; OSM tiles require a referer, so send just our origin.
    referrerPolicy: "strict-origin-when-cross-origin",
    attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap contributors</a>',
  }).addTo(map);

  const coordinates = points.map((point) => [point.lat, point.lng]);
  if (coordinates.length === 1) {
    map.setView(coordinates[0], 15);
  } else {
    map.fitBounds(coordinates, { padding: [24, 24], maxZoom: 19 });
  }
  for (const point of points) {
    const popup = farmPopup(point);
    const marker = leaflet.circleMarker([point.lat, point.lng], {
      radius: touch ? 11 : 8,
      color: point.trusted ? forest : harvest,
      fillColor: point.trusted ? forest : "#fff",
      fillOpacity: 1,
      weight: 2,
      dashArray: point.trusted ? null : "3 2",
    }).addTo(map).bindPopup(popup);

    const path = marker.getElement();
    path.setAttribute("tabindex", "0");
    path.setAttribute("role", "button");
    path.setAttribute("aria-label", point.name);
    path.addEventListener("keydown", (event) => {
      if (event.key !== "Enter" && event.key !== " ") return;
      event.preventDefault();
      event.stopPropagation();
      marker.openPopup();
      popup.querySelector("a").focus();
    });
  }
  container.querySelector("p").remove();

  // A touchpad pinch arrives as a wheel event with ctrlKey set (Chrome, Edge, Firefox), and so does
  // Ctrl + scroll. Those zoom the map, not the page. A plain two-finger scroll keeps scrolling the page,
  // with a short hint, so the map never traps the page.
  const hint = document.createElement("div");
  hint.className = "farm-map-hint";
  hint.setAttribute("aria-hidden", "true");
  hint.textContent = /Mac|iPhone|iPad/.test(navigator.platform) ? "Pinch or \u2318 + scroll to zoom the map" : "Pinch or Ctrl + scroll to zoom the map";
  container.append(hint);
  let hintTimer;
  function showHint() {
    hint.classList.add("is-visible");
    clearTimeout(hintTimer);
    hintTimer = setTimeout(() => hint.classList.remove("is-visible"), 1400);
  }

  function zoomBy(steps, clientX, clientY) {
    const rect = container.getBoundingClientRect();
    const point = leaflet.point(clientX - rect.left, clientY - rect.top);
    const zoom = Math.min(map.getMaxZoom(), Math.max(map.getMinZoom(), map.getZoom() + steps));
    map.setZoomAround(point, zoom, { animate: false });
  }

  container.addEventListener("wheel", (event) => {
    if (!event.ctrlKey && !event.metaKey) {
      showHint();
      return;
    }
    event.preventDefault();
    hint.classList.remove("is-visible");
    // Pinch deltas are small and frequent; mouse-wheel deltas are about 100 per notch, or 3 in lines.
    const pixels = event.deltaMode === 1 ? event.deltaY * 33 : event.deltaY;
    zoomBy(Math.max(-1, Math.min(1, -pixels / 100)), event.clientX, event.clientY);
  }, { passive: false });

  // Safari on a Mac reports a touchpad pinch as gesture events instead of ctrl + wheel.
  let gestureStart = null;
  container.addEventListener("gesturestart", (event) => {
    event.preventDefault();
    gestureStart = map.getZoom();
  });
  container.addEventListener("gesturechange", (event) => {
    event.preventDefault();
    if (gestureStart === null) return;
    const zoom = gestureStart + Math.log2(event.scale);
    zoomBy(zoom - map.getZoom(), event.clientX, event.clientY);
  });
  container.addEventListener("gestureend", (event) => {
    event.preventDefault();
    gestureStart = null;
  });
})();
