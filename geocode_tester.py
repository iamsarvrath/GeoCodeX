import math

# === CONFIGURATION ===
CENTER_LAT = 18.463625    # Arena center latitude (admin-set in production)
CENTER_LON = 73.868198    # Arena center longitude
ARENA_SIZE_M = 23323      # ~23 km per side → ~544 km²
CELL_SIZE_M = 3           # Each cell is 3 m × 3 m
CODE_ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
CODE_LENGTH = 5

# === PRECOMPUTED CONSTANTS ===
METERS_PER_DEG_LAT = 111_320
METERS_PER_DEG_LON = METERS_PER_DEG_LAT * math.cos(math.radians(CENTER_LAT))
GRID_CELLS_PER_SIDE = int(ARENA_SIZE_M / CELL_SIZE_M)
HALF_SIZE_M = ARENA_SIZE_M / 2
TOP_LAT = CENTER_LAT + HALF_SIZE_M / METERS_PER_DEG_LAT
LEFT_LON = CENTER_LON - HALF_SIZE_M / METERS_PER_DEG_LON


# === HELPERS ===
def base36_encode(number, length):
    if number < 0:
        raise ValueError("Negative numbers not supported")
    chars = []
    if number == 0:
        chars.append("0")
    while number > 0:
        number, r = divmod(number, 36)
        chars.append(CODE_ALPHABET[r])
    while len(chars) < length:
        chars.append("0")
    return "".join(reversed(chars))[:length]


def base36_decode(string):
    value = 0
    for ch in string.upper():
        value = value * 36 + CODE_ALPHABET.index(ch)
    return value


def interleave_bits(x, y):
    result = 0
    for i in range(max(x.bit_length(), y.bit_length())):
        result |= ((y >> i) & 1) << (2 * i)
        result |= ((x >> i) & 1) << (2 * i + 1)
    return result


def deinterleave_bits(z):
    x = y = 0
    i = 0
    while z > 0:
        y |= (z & 1) << i
        z >>= 1
        x |= (z & 1) << i
        z >>= 1
        i += 1
    return x, y


# === GEO ↔ GRID ===
def latlon_to_xy(lat, lon):
    dx_m = (lon - LEFT_LON) * METERS_PER_DEG_LON
    dy_m = (TOP_LAT - lat) * METERS_PER_DEG_LAT
    x = int(dx_m / CELL_SIZE_M)
    y = int(dy_m / CELL_SIZE_M)
    return x, y


def xy_to_latlon(x, y):
    lon = LEFT_LON + (x + 0.5) * CELL_SIZE_M / METERS_PER_DEG_LON
    lat = TOP_LAT - (y + 0.5) * CELL_SIZE_M / METERS_PER_DEG_LAT
    return lat, lon


# === ENCODING / DECODING ===
def latlon_to_code(lat, lon):
    x, y = latlon_to_xy(lat, lon)
    morton = interleave_bits(x, y)
    return base36_encode(morton, CODE_LENGTH)


def code_to_latlon(code):
    morton = base36_decode(code)
    x, y = deinterleave_bits(morton)
    return xy_to_latlon(x, y)


# === CLI TOOL ===
def main():
    print("GeoCodeX Base-36 Test Tool")
    print("===========================")
    print("1. CODE → COORDINATES")
    print("2. COORDINATES → CODE")
    ch = input("Choose option (1 or 2): ").strip()
    if ch == "1":
        code = input("Enter 5-char code: ").strip().upper()
        lat, lon = code_to_latlon(code)
        print(f"{code} → lat={lat:.6f}, lon={lon:.6f}")
    elif ch == "2":
        lat = float(input("Latitude: "))
        lon = float(input("Longitude: "))
        code = latlon_to_code(lat, lon)
        print(f"({lat:.6f}, {lon:.6f}) → {code}")
    else:
        print("Invalid option")

if __name__ == "__main__":
    main()
