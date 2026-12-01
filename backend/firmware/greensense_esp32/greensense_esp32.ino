/*
  GreenSense ESP32 firmware  (v2: 7-in-1 soil sensor over RS485)

  - reads the soil sensor and POSTs it to the API every READING_EVERY_MS
      * SENSOR_7IN1  : RS485 Modbus 7-in-1 probe -> moisture, temperature, EC, pH, N, P, K
      * SENSOR_ANALOG: the old capacitive probe on GPIO34 -> moisture only
  - polls for an irrigation command, switches the relay for the requested time
  - acknowledges Executing and Completed (retries until the server confirms)
  - while the valve is open it checks every 5 s, and closes at once if the app pressed stop

  The API contract is unchanged: the new fields are optional, so an old board
  that sends only {"moisture":..} keeps working.

  NOT COMPILED OR TESTED ON HARDWARE by the author of this file. First flash it
  with SENSOR_DEBUG = true, open Serial Monitor at 115200 and check that the
  printed values make sense (see "CHECK YOUR SENSOR" below).

  Board: any ESP32 dev board. Arduino IDE -> "ESP32 Dev Module". No extra libraries.

  Wiring (7-in-1, needs a MAX485 / "RS485 to TTL" module):
      Sensor brown  (VCC)  -> 12 V supply +   (most 7-in-1 probes need 5-30 V; check the label)
      Sensor black  (GND)  -> 12 V supply -  AND  ESP32 GND  (common ground!)
      Sensor yellow (A)    -> MAX485 A
      Sensor blue   (B)    -> MAX485 B
      MAX485 RO -> GPIO16 (RX2)     MAX485 DI -> GPIO17 (TX2)
      MAX485 DE + RE (tied together) -> GPIO4
      MAX485 VCC -> 3V3 (or 5V for 5 V-only modules), GND -> GND
      (Colours differ between makers: trust the sheet that came with your probe.)
  Relay IN (or LED + 220 ohm) -> GPIO2.

  CHECK YOUR SENSOR
  Cheap 7-in-1 probes use one of two register maps. Turn SENSOR_DEBUG on, put the
  probe in moist soil and read the log:
     MAP_CONTIGUOUS (default): registers 0..6 = moisture, temp, EC, pH, N, P, K
     MAP_JXBS               : moisture 0x12, temp 0x13, EC 0x15, pH 0x06, N 0x1E, P 0x1F, K 0x20
  Moisture should be 10-60 %, temperature close to the room, pH 5-9. If the
  numbers are nonsense, switch SENSOR_MAP. If moisture reads 10x too big, change
  MOISTURE_SCALE etc. The probe's datasheet is the final word.
*/
#include <WiFi.h>
#include <HTTPClient.h>

// ===================== SETTINGS: edit these =====================
const char* WIFI_SSID  = "YOUR_WIFI_NAME";
const char* WIFI_PASS  = "YOUR_WIFI_PASSWORD";
// IP address of the PC that runs `npm run dev` (ipconfig -> IPv4), or your HTTPS server.
const char* API_BASE   = "http://192.168.1.50:3000";
const char* DEVICE_KEY = "gs_demo_device_key_001";

enum SensorKind { SENSOR_ANALOG, SENSOR_7IN1 };
const SensorKind SENSOR_KIND = SENSOR_7IN1;
const bool SENSOR_DEBUG = true;   // prints raw registers; set false when values look right

// --- 7-in-1 (RS485 Modbus RTU) ---
enum SensorMap { MAP_CONTIGUOUS, MAP_JXBS };
const SensorMap SENSOR_MAP = MAP_CONTIGUOUS;
const uint8_t   MODBUS_ADDR = 0x01;   // factory default on almost all probes
const uint32_t  MODBUS_BAUD = 9600;   // some probes ship at 4800
const int RS485_RX = 16, RS485_TX = 17, RS485_DE = 4;
// Register value -> real unit. Most probes: moisture/temp x0.1, pH x0.1 (JXBS: x0.01).
const float MOISTURE_SCALE = 0.1;     // %
const float TEMP_SCALE     = 0.1;     // degrees C (signed)
const float EC_SCALE       = 1.0;     // uS/cm
const float PH_SCALE       = (SENSOR_MAP == MAP_JXBS) ? 0.01 : 0.1;
const float NPK_SCALE      = 1.0;     // mg/kg

// --- old analog probe ---
const int MOISTURE_PIN = 34;
const int RAW_DRY = 3200;   // raw value in air
const int RAW_WET = 1400;   // raw value in a glass of water

// --- valve / relay ---
const int  OUTPUT_PIN        = 2;
const bool OUTPUT_ACTIVE_LOW = false;  // true for relay boards that switch on LOW

const unsigned long READING_EVERY_MS = 30000;   // 7-in-1 probes need ~1 s per read; 30 s is plenty
const unsigned long POLL_EVERY_MS    = 3000;
const unsigned long STOP_CHECK_MS    = 5000;    // while open: ask the server if the app pressed stop
const unsigned long MAX_RUN_MIN      = 45;      // hard safety cap, same as the server
const unsigned long MS_PER_MINUTE    = 60000UL; // 10000UL = a "minute" in 10 s for rehearsal
// =================================================================

unsigned long lastReading = 0, lastPoll = 0, lastStopCheck = 0;
long activeCommand = 0;
unsigned long irrigationEndsAt = 0;
String pendingAck = "";   // "Completed" or "Failed" while waiting for the server to confirm

void setOutput(bool on) {
  digitalWrite(OUTPUT_PIN, (on != OUTPUT_ACTIVE_LOW) ? HIGH : LOW);
}

void connectWifi() {
  if (WiFi.status() == WL_CONNECTED) return;
  Serial.printf("Connecting to %s ", WIFI_SSID);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 15000) { delay(500); Serial.print("."); }
  Serial.println(WiFi.status() == WL_CONNECTED ? " connected" : " FAILED");
}

// Returns the HTTP status code (or -1) and fills `response`.
int request(const char* method, const String& path, const String& body, String& response) {
  if (WiFi.status() != WL_CONNECTED) return -1;
  HTTPClient http;
  http.setTimeout(5000);
  http.begin(String(API_BASE) + path);
  http.addHeader("X-Device-Key", DEVICE_KEY);
  http.addHeader("Content-Type", "application/json");
  int code = (String(method) == "GET") ? http.GET() : http.POST(body);
  response = (code > 0) ? http.getString() : "";
  http.end();
  return code;
}

// Tiny JSON helper: enough for {"data":{"id":12,"durationMinutes":1,"status":"Sent"}}
long jsonNumber(const String& json, const char* key) {
  int i = json.indexOf(String("\"") + key + "\":");
  if (i < 0) return -1;
  return json.substring(i + strlen(key) + 3).toInt();
}

// ───────────────────── Modbus RTU (no library) ─────────────────────
uint16_t crc16(const uint8_t* buf, int len) {
  uint16_t crc = 0xFFFF;
  for (int i = 0; i < len; i++) {
    crc ^= buf[i];
    for (int b = 0; b < 8; b++) crc = (crc & 1) ? (crc >> 1) ^ 0xA001 : crc >> 1;
  }
  return crc;
}

// Reads `count` holding registers (function 0x03) starting at `start`.
// Returns true and fills `out` only if the reply is complete and the CRC matches.
bool modbusRead(uint16_t start, uint8_t count, uint16_t* out) {
  uint8_t req[8] = { MODBUS_ADDR, 0x03, (uint8_t)(start >> 8), (uint8_t)start, 0x00, count, 0, 0 };
  uint16_t c = crc16(req, 6);
  req[6] = c & 0xFF; req[7] = c >> 8;

  while (Serial2.available()) Serial2.read();      // drop old bytes
  digitalWrite(RS485_DE, HIGH);                     // transmit
  Serial2.write(req, 8);
  Serial2.flush();
  digitalWrite(RS485_DE, LOW);                      // receive

  const int expected = 5 + 2 * count;               // addr, fn, bytes, data..., crc(2)
  uint8_t resp[64];
  int n = 0;
  unsigned long t0 = millis();
  while (n < expected && millis() - t0 < 1000) {
    if (Serial2.available()) resp[n++] = Serial2.read();
  }
  if (n < expected) { if (SENSOR_DEBUG) Serial.printf("modbus 0x%02X: timeout (%d bytes)\n", start, n); return false; }
  if (resp[0] != MODBUS_ADDR || resp[1] != 0x03 || resp[2] != 2 * count) {
    if (SENSOR_DEBUG) Serial.printf("modbus 0x%02X: bad header\n", start);
    return false;
  }
  uint16_t got = resp[expected - 2] | (resp[expected - 1] << 8);
  if (got != crc16(resp, expected - 2)) { if (SENSOR_DEBUG) Serial.println("modbus: CRC error"); return false; }
  for (int i = 0; i < count; i++) out[i] = (resp[3 + 2 * i] << 8) | resp[4 + 2 * i];
  return true;
}

struct SoilReading {
  bool ok = false;
  float moisture = 0, temperature = 0, ec = 0, ph = 0, n = 0, p = 0, k = 0;
  bool hasChem = false;   // EC, pH, NPK present
};

SoilReading read7in1() {
  SoilReading r;
  uint16_t moist, temp, ec, ph, npk[3];
  bool ok;
  if (SENSOR_MAP == MAP_CONTIGUOUS) {
    uint16_t v[7];
    ok = modbusRead(0x0000, 7, v);
    if (ok) { moist = v[0]; temp = v[1]; ec = v[2]; ph = v[3]; npk[0] = v[4]; npk[1] = v[5]; npk[2] = v[6]; }
    if (ok && SENSOR_DEBUG)
      Serial.printf("raw regs 0..6: %u %u %u %u %u %u %u\n", v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
  } else {
    uint16_t mt[2];
    ok = modbusRead(0x0012, 2, mt) && modbusRead(0x0015, 1, &ec) &&
         modbusRead(0x0006, 1, &ph) && modbusRead(0x001E, 3, npk);
    if (ok) { moist = mt[0]; temp = mt[1]; }
    if (ok && SENSOR_DEBUG)
      Serial.printf("raw: moist=%u temp=%u ec=%u ph=%u n=%u p=%u k=%u\n", moist, temp, ec, ph, npk[0], npk[1], npk[2]);
  }
  if (!ok) return r;

  r.moisture    = moist * MOISTURE_SCALE;
  r.temperature = (int16_t)temp * TEMP_SCALE;       // signed: below 0 C comes as 0xFFxx
  r.ec          = ec * EC_SCALE;
  r.ph          = ph * PH_SCALE;
  r.n           = npk[0] * NPK_SCALE;
  r.p           = npk[1] * NPK_SCALE;
  r.k           = npk[2] * NPK_SCALE;

  // Reject impossible values instead of sending garbage to the map.
  if (r.moisture < 0 || r.moisture > 100 || r.temperature < -40 || r.temperature > 85) {
    Serial.printf("rejected: moisture=%.1f temp=%.1f (check SENSOR_MAP / scales)\n", r.moisture, r.temperature);
    return r;
  }
  r.ok = true;
  r.hasChem = r.ph > 0 && r.ph <= 14 && r.ec >= 0 && r.ec <= 20000;
  if (!r.hasChem) Serial.printf("EC/pH out of range (ec=%.0f ph=%.2f): sending moisture+temp only\n", r.ec, r.ph);
  return r;
}

SoilReading readAnalog() {
  SoilReading r;
  long sum = 0;
  for (int i = 0; i < 10; i++) { sum += analogRead(MOISTURE_PIN); delay(5); }
  int raw = sum / 10;
  r.moisture = constrain(map(raw, RAW_DRY, RAW_WET, 0, 100), 0, 100);
  if (SENSOR_DEBUG) Serial.printf("raw=%d -> %.0f%%\n", raw, r.moisture);
  r.ok = true;
  return r;
}

void sendReading() {
  SoilReading r = (SENSOR_KIND == SENSOR_7IN1) ? read7in1() : readAnalog();
  if (!r.ok) { Serial.println("no valid reading, nothing sent"); return; }   // never send fake numbers

  String body = String("{\"moisture\":") + String(r.moisture, 1);
  if (SENSOR_KIND == SENSOR_7IN1) {
    body += String(",\"temperature\":") + String(r.temperature, 1);
    if (r.hasChem) {
      body += String(",\"ec\":") + String(r.ec, 0);
      body += String(",\"ph\":") + String(r.ph, 2);
      body += String(",\"nitrogen\":") + String(r.n, 0);
      body += String(",\"phosphorus\":") + String(r.p, 0);
      body += String(",\"potassium\":") + String(r.k, 0);
    }
  }
  body += "}";

  String resp;
  int code = request("POST", "/api/device/readings", body, resp);
  Serial.printf("reading %s -> HTTP %d\n", body.c_str(), code);
  if (code == 409) Serial.println("  sensor is not on the map: add it in the app first");
}

void pollCommand() {
  String resp;
  int code = request("GET", "/api/device/commands/next", "", resp);
  if (code != 200 || resp.indexOf("\"data\":null") >= 0) return;
  long id = jsonNumber(resp, "id");
  long minutes = jsonNumber(resp, "durationMinutes");
  if (id < 1 || minutes < 1) return;
  if (minutes > (long)MAX_RUN_MIN) minutes = MAX_RUN_MIN;

  // Tell the server we are starting; only switch on if it accepted (cancelled commands get 409).
  String ackResp;
  int ack = request("POST", String("/api/device/commands/") + id + "/ack", "{\"status\":\"Executing\"}", ackResp);
  if (ack != 200) { Serial.printf("start ack refused (HTTP %d), not irrigating\n", ack); return; }
  activeCommand = id;
  irrigationEndsAt = millis() + (unsigned long)minutes * MS_PER_MINUTE;
  setOutput(true);
  Serial.printf("IRRIGATING command %ld for %ld min\n", id, minutes);
}

void setup() {
  Serial.begin(115200);
  pinMode(OUTPUT_PIN, OUTPUT);
  setOutput(false);                 // always start closed
  analogReadResolution(12);
  if (SENSOR_KIND == SENSOR_7IN1) {
    pinMode(RS485_DE, OUTPUT);
    digitalWrite(RS485_DE, LOW);
    Serial2.begin(MODBUS_BAUD, SERIAL_8N1, RS485_RX, RS485_TX);
  }
  connectWifi();
}

void loop() {
  connectWifi();
  unsigned long now = millis();

  if (activeCommand != 0 && pendingAck == "" && (long)(now - irrigationEndsAt) >= 0) {
    setOutput(false);
    pendingAck = "Completed";
    Serial.println("OUTPUT OFF, reporting completion");
  }

  if (pendingAck != "") {           // keep retrying until the server confirms
    String resp;
    int code = request("POST", String("/api/device/commands/") + activeCommand + "/ack",
                       String("{\"status\":\"") + pendingAck + "\"}", resp);
    Serial.printf("ack %s -> HTTP %d\n", pendingAck.c_str(), code);
    if (code == 200 || code == 409 || code == 404) { pendingAck = ""; activeCommand = 0; }
    delay(1000);
    return;
  }

  // Valve open: repeat "Executing" every few seconds. 200 = keep going,
  // 409/404 = the order was cancelled in the app ("Stop all valves"): close now.
  if (activeCommand != 0 && now - lastStopCheck >= STOP_CHECK_MS) {
    lastStopCheck = now;
    String resp;
    int code = request("POST", String("/api/device/commands/") + activeCommand + "/ack",
                       "{\"status\":\"Executing\"}", resp);
    if (code == 409 || code == 404) {
      setOutput(false);
      Serial.printf("STOPPED from the app (command %ld)\n", activeCommand);
      activeCommand = 0;
      return;
    }
  }

  // First reading right after boot, then every READING_EVERY_MS.
  if (lastReading == 0 || now - lastReading >= READING_EVERY_MS) { lastReading = now ? now : 1; sendReading(); }
  if (activeCommand == 0 && now - lastPoll >= POLL_EVERY_MS) { lastPoll = now; pollCommand(); }
  delay(50);
}
