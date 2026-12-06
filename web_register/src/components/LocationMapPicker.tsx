import { useEffect, useRef, useState } from 'react';
import L from 'leaflet';
import { Crosshair, Search } from 'lucide-react';

interface LocationMapPickerProps {
  lat: number;
  lng: number;
  radiusM: number;
  readOnly?: boolean;
  onChange?: (nextLat: number, nextLng: number) => void;
  onDetectedArea?: (city: string, state: string) => void;
}

const DEFAULT_PIN_SVG = L.divIcon({
  className: 'naksha-map-pin',
  html: `<div style="width:28px;height:28px;border-radius:999px;background:#703830;border:3px solid #ffffff;box-shadow:0 3px 10px rgba(0,0,0,0.35);display:flex;align-items:center;justify-content:center;"><div style="width:8px;height:8px;border-radius:999px;background:#ffffff;"></div></div>`,
  iconSize: [28, 28],
  iconAnchor: [14, 14],
});

export function LocationMapPicker({
  lat,
  lng,
  radiusM,
  readOnly = false,
  onChange,
  onDetectedArea,
}: LocationMapPickerProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<L.Map | null>(null);
  const markerRef = useRef<L.Marker | null>(null);
  const circleRef = useRef<L.Circle | null>(null);
  const [locating, setLocating] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [searchMessage, setSearchMessage] = useState('');

  useEffect(() => {
    if (!containerRef.current || mapRef.current) return;

    const map = L.map(containerRef.current, {
      center: [lat, lng],
      zoom: 15,
      scrollWheelZoom: !readOnly,
    });

    L.tileLayer('https://tile.openstreetmap.de/{z}/{x}/{y}.png', {
      maxZoom: 18,
      attribution: '&copy; OpenStreetMap contributors',
    }).addTo(map);

    const marker = L.marker([lat, lng], {
      icon: DEFAULT_PIN_SVG,
      draggable: !readOnly,
    }).addTo(map);

    const circle = L.circle([lat, lng], {
      radius: radiusM,
      color: '#703830',
      fillColor: '#703830',
      fillOpacity: 0.1,
      weight: 1.5,
    }).addTo(map);

    if (!readOnly) {
      marker.on('dragend', () => {
        const pos = marker.getLatLng();
        onChange?.(Number(pos.lat.toFixed(6)), Number(pos.lng.toFixed(6)));
      });

      map.on('click', (e: L.LeafletMouseEvent) => {
        onChange?.(Number(e.latlng.lat.toFixed(6)), Number(e.latlng.lng.toFixed(6)));
      });
    }

    mapRef.current = map;
    markerRef.current = marker;
    circleRef.current = circle;

    return () => {
      map.remove();
      mapRef.current = null;
      markerRef.current = null;
      circleRef.current = null;
    };
  }, []);

  useEffect(() => {
    const map = mapRef.current;
    const marker = markerRef.current;
    const circle = circleRef.current;
    if (!map || !marker || !circle) return;
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return;

    marker.setLatLng([lat, lng]);
    circle.setLatLng([lat, lng]);
    circle.setRadius(radiusM);
    map.panTo([lat, lng], { animate: !window.matchMedia('(prefers-reduced-motion: reduce)').matches });
  }, [lat, lng, radiusM]);

  async function reverseDetectArea(targetLat: number, targetLng: number) {
    if (!onDetectedArea) return;
    try {
      const resp = await fetch(
        `https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${targetLat}&lon=${targetLng}`
      );
      if (!resp.ok) return;
      const data = await resp.json();
      const addr = data?.address ?? {};
      const city = addr.city || addr.town || addr.village || addr.county || '';
      const state = addr.state || '';
      if (city || state) {
        onDetectedArea(String(city), String(state));
      }
    } catch {
      // Optional enrichment only.
    }
  }

  function handleUseCurrentGps() {
    if (!navigator.geolocation) {
      setSearchMessage('Browser GPS is unavailable on this device.');
      return;
    }
    setLocating(true);
    setSearchMessage('');
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        const nextLat = Number(pos.coords.latitude.toFixed(6));
        const nextLng = Number(pos.coords.longitude.toFixed(6));
        onChange?.(nextLat, nextLng);
        void reverseDetectArea(nextLat, nextLng);
        setLocating(false);
      },
      () => {
        setSearchMessage('Could not read GPS location. Drop a pin or enter coordinates.');
        setLocating(false);
      },
      { enableHighAccuracy: true, timeout: 10000 }
    );
  }

  async function handleSearchPlace() {
    const q = searchQuery.trim();
    if (!q) return;
    setSearchMessage('Searching coordinates...');
    try {
      const resp = await fetch(
        `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&q=${encodeURIComponent(q)}`
      );
      const list = await resp.json();
      if (Array.isArray(list) && list.length > 0) {
        const hit = list[0];
        const nextLat = Number(parseFloat(hit.lat).toFixed(6));
        const nextLng = Number(parseFloat(hit.lon).toFixed(6));
        onChange?.(nextLat, nextLng);
        void reverseDetectArea(nextLat, nextLng);
        mapRef.current?.setView([nextLat, nextLng], 16);
        setSearchMessage('');
      } else {
        setSearchMessage('No exact match found. Try clicking directly on the map.');
      }
    } catch {
      setSearchMessage('Map search unavailable right now.');
    }
  }

  return (
    <div>
      {!readOnly && (
        <div
          style={{
            display: 'flex',
            gap: 8,
            flexWrap: 'wrap',
            marginBottom: 10,
          }}
        >
          <div style={{ display: 'flex', gap: 8, flex: '1 1 260px' }}>
            <input
              type="text"
              className="input"
              aria-label="Search for a place on the map" placeholder="Find a place or town"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') {
                  e.preventDefault();
                  void handleSearchPlace();
                }
              }}
            />
            <button
              type="button"
              className="btn btn-outline"
              onClick={() => void handleSearchPlace()}
            >
              <Search size={16} /> Find
            </button>
          </div>
          <button
            type="button"
            className="btn btn-tonal"
            disabled={locating}
            onClick={handleUseCurrentGps}
          >
            <Crosshair size={16} />
            {locating ? 'Locating...' : 'Use Live GPS'}
          </button>
        </div>
      )}

      <div ref={containerRef} style={{ width: '100%', height: 320 }} />

      {searchMessage && (
        <div className="field-hint" style={{ color: 'var(--accent)', marginTop: 6 }}>
          {searchMessage}
        </div>
      )}
      {!readOnly && (
        <div className="field-hint" style={{ marginTop: 6 }}>
          Click anywhere on the map or drag the pin to set the exact monument entrance. Shaded circle = geofence trigger radius ({radiusM} m).
        </div>
      )}
    </div>
  );
}
