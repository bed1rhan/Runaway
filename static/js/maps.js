
const MAP_COLORS = {
    background: "#20241e",
    country: "#b6bf94",
    city: "#c4b99d",
    landmark: "#b86554",
    visited: "#788b60",
    unvisited: "#353a31",
    border: "#777c69"
};

function createMap(element, center, zoom) {

    const map = L.map(element, {
        scrollWheelZoom: false,
        minZoom: 2,
        maxZoom: 18,
        worldCopyJump: true
    }).setView(center, zoom);

    L.tileLayer(
        "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
        {
            attribution:
                '&copy; <a href="https://www.openstreetmap.org/copyright">' +
                'OpenStreetMap</a> contributors',

            maxZoom: 19,
            className: "runaway-map-tiles"
        }
    ).addTo(map);

    return map;
}


function createPopup(place) {

    const container = document.createElement("div");
    container.className = "map-popup";

    const heading = document.createElement("strong");
    heading.textContent = place.name;

    const link = document.createElement("a");
    link.href = "/places/" + Number(place.place_id);
    link.textContent = "Atlas kaydini incele";

    container.appendChild(heading);

    if (place.score !== null && place.score !== undefined) {

        const score = document.createElement("span");
        score.textContent = Number(place.score).toFixed(2) + " / 10";

        container.appendChild(score);
    }

    container.appendChild(link);

    return container;
}


function createMarker(place) {

    const radius = {
        country: 8,
        city: 5,
        landmark: 4
    };

    return L.circleMarker(
        [place.latitude, place.longitude],
        {
            radius: radius[place.place_type] || 5,
            color: "#151714",
            weight: 1,
            fillColor: MAP_COLORS[place.place_type],
            fillOpacity: 0.9
        }
    ).bindPopup(createPopup(place));
}


async function loadJSON(url) {

    const response = await fetch(url);

    if (!response.ok) {
        throw new Error("Veri yuklenemedi: " + response.status);
    }

    return response.json();
}


function showMapError(element) {

    element.textContent = "Harita su anda yuklenemiyor.";
    element.classList.add("map-error");
}


async function initAtlas() {

    const element = document.getElementById("atlasMap");

    if (!element) return;

    try {

        const places = await loadJSON("/api/atlas");

        const map = createMap(element, [25, 15], 2);

        const layers = {
            country: L.layerGroup(),
            city: L.layerGroup(),
            landmark: L.layerGroup()
        };

        places.forEach(place => {

            if (layers[place.place_type]) {
                createMarker(place).addTo(layers[place.place_type]);
            }

        });

        layers.country.addTo(map);
        layers.city.addTo(map);

        L.control.layers(null, {
            "Ulkeler": layers.country,
            "Sehirler": layers.city,
            "Turistik Noktalar": layers.landmark
        }, {
            collapsed: false
        }).addTo(map);

        window.runawayAtlasMap = map;

        setTimeout(() => map.invalidateSize(), 100);

    } catch (error) {

        console.error(error);
        showMapError(element);

    }
}


async function initLocation() {

    const element = document.getElementById("locationMap");

    if (!element) return;

    try {

        const place = await loadJSON(
            "/api/location/" + element.dataset.placeId
        );

        if (place.latitude === null || place.longitude === null) {

            element.textContent = "Konum bilgisi henuz mevcut degil.";
            element.classList.add("map-error");

            return;
        }

        const zoomLevels = {
            country: 5,
            city: 11,
            landmark: 15
        };

        const map = createMap(
            element,
            [place.latitude, place.longitude],
            zoomLevels[place.place_type] || 10
        );

        createMarker(place).addTo(map);

        const coordinates = document.getElementById("coordinates");

        if (coordinates) {

            const latitude = Number(place.latitude);
            const longitude = Number(place.longitude);

            coordinates.textContent =
                Math.abs(latitude).toFixed(4) +
                (latitude >= 0 ? "° N" : "° S") +
                " / " +
                Math.abs(longitude).toFixed(4) +
                (longitude >= 0 ? "° E" : "° W");
        }

    } catch (error) {

        console.error(error);
        showMapError(element);

    }
}


async function initPassport() {

    const element = document.getElementById("passportMap");

    if (!element) return;

    try {

        const visits = await loadJSON(
            "/api/passport/" +
            encodeURIComponent(element.dataset.username)
        );

        const boundaries = await loadJSON(
            "/static/data/countries.geojson"
        );

        const visitedCodes = new Set(
            visits
                .filter(place => place.place_type === "country")
                .map(place => place.iso_code)
        );

        const map = L.map(element, {
            scrollWheelZoom: false,
            minZoom: 1,
            maxZoom: 8
        }).setView([20, 10], 2);

        L.geoJSON(boundaries, {

            style: function(feature) {

                const properties = feature.properties;

                const code =
                    properties["ISO3166-1-Alpha-2"] ||
                    properties.ISO_A2 ||
                    properties.iso_a2;

                const visited = visitedCodes.has(code);

                return {
                    fillColor: visited
                        ? MAP_COLORS.visited
                        : MAP_COLORS.unvisited,

                    color: MAP_COLORS.border,
                    weight: 0.5,
                    fillOpacity: 1
                };
            },

            onEachFeature: function(feature, layer) {

    const properties = feature.properties;

    const code =
        properties["ISO3166-1-Alpha-2"] ||
        properties.ISO_A2 ||
        properties.iso_a2;

    const country = visits.find(place =>
        place.place_type === "country" &&
        place.iso_code === code
    );

    const name = country
        ? country.name
        : properties.name ||
          properties.ADMIN ||
          properties.NAME ||
          "Unknown";

    const tooltip = document.createElement("span");
    tooltip.textContent = name;

    layer.bindTooltip(tooltip, {
        sticky: true
    });

    layer.on("mouseover", function() {

        layer.setStyle({
            weight: 1.5,
            color: "#b6bf94"
        });

    });

    layer.on("mouseout", function() {

        layer.setStyle({
            weight: 0.5,
            color: MAP_COLORS.border
        });

    });

    layer.on("click", function() {

        const content = document.createElement("div");
        content.className = "map-popup";

        const title = document.createElement("strong");
        title.textContent = name;

        content.appendChild(title);

        const status = document.createElement("span");

        status.textContent = country
            ? "Ziyaret edildi"
            : "Henüz ziyaret edilmedi";

        content.appendChild(status);

        if (country) {

            const date = document.createElement("span");

            date.textContent =
                "İlk ziyaret: " +
                new Date(country.first_visit_date)
                    .toLocaleDateString("tr-TR", {
                        timeZone: "UTC"
                    });

            content.appendChild(date);

            const link = document.createElement("a");

            link.href = "/places/" + country.place_id;
            link.textContent = "Atlas kaydını incele →";

            content.appendChild(link);
        }

        layer.bindPopup(content).openPopup();

    });

}

        }).addTo(map);

        visits.forEach(place => {

            if (
                place.place_type !== "country" &&
                place.latitude !== null &&
                place.longitude !== null
            ) {

                createMarker(place).addTo(map);
            }
        });

        map.attributionControl.addAttribution(
            'Boundaries: <a href="https://github.com/datasets/geo-countries">' +
            'Geo Countries</a>'
        );

    } catch (error) {

        console.error(error);
        showMapError(element);

    }
}


document.addEventListener("DOMContentLoaded", () => {

    initAtlas();
    initLocation();
    initPassport();

});

async function initPhotoCredit() {

    const element = document.getElementById("photoCredit");

    if (!element) return;

    try {

        const place = await loadJSON(
            "/api/location/" + element.dataset.placeId
        );

        if (!place.image_source) return;

        element.hidden = false;

        element.append(
            "Fotograf: " +
            (place.image_author || "Wikimedia Commons") +
            " | "
        );

        const source = document.createElement("a");

        source.href = place.image_source;
        source.target = "_blank";
        source.rel = "noopener noreferrer";
        source.textContent = "Kaynak";

        element.appendChild(source);
        element.append(" | ");

        if (place.image_license_url) {

            const license = document.createElement("a");

            license.href = place.image_license_url;
            license.target = "_blank";
            license.rel = "noopener noreferrer";
            license.textContent = place.image_license || "Lisans";

            element.appendChild(license);

        } else {

            element.append(place.image_license || "");

        }

        element.append(
            " | Boyutlandirilmis ve JPEG formatina donusturulmustur."
        );

    } catch (error) {

        console.error(error);

    }
}

document.addEventListener("DOMContentLoaded", initPhotoCredit);