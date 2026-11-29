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
  const map = leaflet.map(container, { scrollWheelZoom: false, dragging: !touch });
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
})();
