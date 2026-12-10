#include "ui/inker.h"
#include "net/client.h"
#include <QAbstractNetworkCache>
#include <QBuffer>
#include <QEventLoop>
#include <QImageReader>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QQmlNetworkAccessManagerFactory>
#include <QRunnable>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <array>
#include <cmath>
#include <cstring>
#include <emmintrin.h>
#include <vector>

#ifdef _DEBUG
// without this a debug build takes a second for each step of a picture
#pragma runtime_checks("", off)
#pragma optimize("gt", on)
#endif

namespace {

// four floats a point, a whole SSE register
struct Field {
    int w, h;
    std::vector<float> values;
    float *v;
    Field(int width, int height) : w(width), h(height), values((size_t(width) * height + 3) * 4), v(values.data()) {}
    // reuses a buffer the thread keeps for its next picture
    Field(int width, int height, std::vector<float> &room) : w(width), h(height) {
        if (room.size() < size_t(width) * height * 4) room.resize(size_t(width) * height * 4);
        v = room.data();
    }
    Field(const Field &other) : w(other.w), h(other.h), values(other.values), v(values.data()) {}
    Field(Field &&other) = default;
    Field &operator=(Field &&other) = default;
    int size() const { return w * h; }
    float *row(int y) const { return v + size_t(y < 0 ? 0 : y < h ? y : h - 1) * w * 4; }
};

const __m128 kSign = _mm_set1_ps(-0.f), kOne = _mm_set1_ps(1), kHalf = _mm_set1_ps(.5f);
__m128 whole(__m128 x) { return _mm_cvtepi32_ps(_mm_cvttps_epi32(x)); }
__m128 within(__m128 x, __m128 most) { return _mm_min_ps(_mm_max_ps(x, _mm_setzero_ps()), most); }

float bell(float x, float sigma) { return std::exp(-x * x / (2 * sigma * sigma)); }
float held(float x) { return x < 0 ? 0 : x > 1 ? 1 : x; }

// work gets each row with r points of padding, along rows then columns, and writes the new row
template <class Work>
void sweep(Field &f, int r, const Work &work) {
    static thread_local std::vector<float> room;
    const Field side(f.w, f.h, room);
    const std::unique_ptr<const float *[]> rows(new const float *[2 * r + 1]);
    std::vector<float> line(size_t(f.w + 2 * r) * 4);
    float *const start = line.data() + r * 4;
    for (int i = 0; i <= 2 * r; ++i) rows[i] = line.data() + i * 4;
    for (int y = 0; y < f.h; ++y) {
        const float *row = f.row(y);
        std::memcpy(start, row, size_t(f.w) * 16);
        for (int i = 1; i <= r; ++i) {
            std::memcpy(start - i * 4, row, 16);
            std::memcpy(start + (f.w - 1 + i) * 4, row + (f.w - 1) * 4, 16);
        }
        work(rows.get() + r, side.row(y));
    }
    for (int y = 0; y < f.h; ++y) {
        for (int i = 0; i <= 2 * r; ++i) rows[i] = side.row(y + i - r);
        work(rows.get() + r, f.row(y));
    }
}

void blur(Field &f, float sigma) {
    const int r = int(std::ceil(3 * sigma));
    std::vector<__m128> weight(r + 1);
    __m128 *const k = weight.data();
    float sum = 0;
    for (int i = 0; i <= r; ++i) sum += bell(float(i), sigma) * (i ? 2 : 1);
    for (int i = 0; i <= r; ++i) k[i] = _mm_set1_ps(bell(float(i), sigma) / sum);
    const int end = f.w * 4;
    sweep(f, r, [k, r, end](const float *const *rows, float *out) {
        for (int x = 0; x < end; x += 4) {
            __m128 v = _mm_mul_ps(_mm_loadu_ps(rows[0] + x), k[0]);
            for (int i = 1; i <= r; ++i) v = _mm_add_ps(v, _mm_mul_ps(_mm_add_ps(_mm_loadu_ps(rows[-i] + x), _mm_loadu_ps(rows[i] + x)), k[i]));
            _mm_storeu_ps(out + x, v);
        }
    });
}

// edge-keeping flatten, weighted by colour nearness; R, G, B in rows of their own for SSE
void flatten(Field &f, int times, int r, float strength, float reach) {
    const int w = f.w, h = f.h, wide = w + 2 * r + 4;
    static thread_local std::vector<float> from, to;
    for (auto *room : {&from, &to})
        if (room->size() < size_t(w + 4) * h * 3) room->resize(size_t(w + 4) * h * 3);
    std::vector<float> line(size_t(wide) * 3);
    const auto rowOf = [w, h](std::vector<float> &all, int y, int c) { return all.data() + (size_t(y < 0 ? 0 : y < h ? y : h - 1) * 3 + c) * (w + 4); };
    for (int y = 0; y < h; ++y)
        for (int c = 0; c < 3; ++c) {
            float *out = rowOf(from, y, c);
            const float *p = f.row(y) + c;
            for (int x = 0; x < w; ++x) out[x] = p[x * 4];
        }
    std::vector<const float *> rows(size_t(2 * r + 1) * 3);
    const float **const mid = rows.data() + size_t(r) * 3;
    std::vector<__m128> away(r + 1);
    for (int i = 0; i <= r; ++i) away[i] = _mm_set1_ps(bell(float(i), reach));
    const __m128 sign = kSign, one = kOne, less = _mm_set1_ps(1 / (32 * strength * strength));
    const auto pass = [&](int y) {
        float *const out[] = {rowOf(to, y, 0), rowOf(to, y, 1), rowOf(to, y, 2)};
        for (int x = 0; x < w; x += 4) {
            const __m128 red = _mm_loadu_ps(mid[0] + x), green = _mm_loadu_ps(mid[1] + x), blue = _mm_loadu_ps(mid[2] + x);
            __m128 reds = red, greens = green, blues = blue, all = one;
            for (int i = 1; i <= r; ++i)
                for (int side = -i * 3; side <= i * 3; side += i * 6) {
                    const __m128 a = _mm_loadu_ps(mid[side] + x), b = _mm_loadu_ps(mid[side + 1] + x), c = _mm_loadu_ps(mid[side + 2] + x);
                    const __m128 off = _mm_add_ps(_mm_add_ps(_mm_andnot_ps(sign, _mm_sub_ps(a, red)), _mm_andnot_ps(sign, _mm_sub_ps(b, green))),
                                                  _mm_andnot_ps(sign, _mm_sub_ps(c, blue)));
                    // (1 - x / 16) to the 16th is near enough to a Gaussian
                    __m128 k = _mm_max_ps(_mm_sub_ps(one, _mm_mul_ps(_mm_mul_ps(off, off), less)), _mm_setzero_ps());
                    k = _mm_mul_ps(k, k);
                    k = _mm_mul_ps(k, k);
                    k = _mm_mul_ps(k, k);
                    k = _mm_mul_ps(_mm_mul_ps(k, k), away[i]);
                    reds = _mm_add_ps(reds, _mm_mul_ps(a, k));
                    greens = _mm_add_ps(greens, _mm_mul_ps(b, k));
                    blues = _mm_add_ps(blues, _mm_mul_ps(c, k));
                    all = _mm_add_ps(all, k);
                }
            const __m128 part = _mm_div_ps(one, all);
            _mm_storeu_ps(out[0] + x, _mm_mul_ps(reds, part));
            _mm_storeu_ps(out[1] + x, _mm_mul_ps(greens, part));
            _mm_storeu_ps(out[2] + x, _mm_mul_ps(blues, part));
        }
    };
    for (; times > 0; --times) {
        for (int i = -r; i <= r; ++i)
            for (int c = 0; c < 3; ++c) mid[i * 3 + c] = line.data() + wide * c + r + i;
        for (int y = 0; y < h; ++y) {
            for (int c = 0; c < 3; ++c) {
                const float *row = rowOf(from, y, c);
                float *start = line.data() + wide * c;
                std::fill(start, start + r, row[0]);
                std::memcpy(start + r, row, size_t(w) * 4);
                std::fill(start + r + w, start + wide, row[w - 1]);
            }
            pass(y);
        }
        from.swap(to);
        for (int y = 0; y < h; ++y) {
            for (int i = -r; i <= r; ++i)
                for (int c = 0; c < 3; ++c) mid[i * 3 + c] = rowOf(from, y + i, c);
            pass(y);
        }
        from.swap(to);
    }
    for (int y = 0; y < h; ++y)
        for (int c = 0; c < 3; ++c) {
            const float *in = rowOf(from, y, c);
            float *p = f.row(y) + c;
            for (int x = 0; x < w; ++x) p[x * 4] = in[x];
        }
}

// red, green and blue as light and two colours, each 0 to 1 with grey at .502
void toLab(Field &f, bool lightOnly = false) {
    static const std::array<float, 256> light = [] {
        std::array<float, 256> all{};
        for (int i = 0; i < 256; ++i) { const float c = i / 255.f; all[i] = c <= .04045f ? c / 12.92f : std::pow((c + .055f) / 1.055f, 2.4f); }
        return all;
    }();
    static const std::array<float, 2050> third = [] {
        std::array<float, 2050> all{};
        for (int i = 0; i < 2050; ++i) { const float t = i / 2048.f; all[i] = t > .008856f ? std::cbrt(t) : 7.787f * t + 16 / 116.f; }
        return all;
    }();
    const float *const linear = light.data(), *const cube = third.data();
    const auto root = [cube](float t) { const float at = t * 2048; const int i = at < 2048 ? int(at) : 2048; return cube[i] + (cube[i + 1] - cube[i]) * (at - i); };
    for (float *p = f.v, *end = p + size_t(f.size()) * 4; p < end; p += 4) {
        const float r = linear[int(p[0] + .5f)], g = linear[int(p[1] + .5f)], b = linear[int(p[2] + .5f)];
        const float y = root(.212671f * r + .715160f * g + .072169f * b);
        p[0] = held((116 * y - 16) / 100);
        if (lightOnly) continue;
        p[1] = (500 * (root((.412453f * r + .357580f * g + .180423f * b) / .950456f) - y) + 128) / 255;
        p[2] = (200 * (y - root((.019334f * r + .119193f * g + .950227f * b) / 1.088754f)) + 128) / 255;
    }
}

Field fieldOf(const QImage &picture) {
    const QImage image = picture.convertToFormat(QImage::Format_RGB32);
    Field f(image.width(), image.height());
    float *p = f.v;
    for (int y = 0; y < f.h; ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < f.w; ++x, p += 4) {
            p[0] = float(qRed(line[x]));
            p[1] = float(qGreen(line[x]));
            p[2] = float(qBlue(line[x]));
        }
    }
    return f;
}

float skin(const float *lab) {
    if (lab[0] <= .5f) return 0;
    const float a = (lab[1] - .502f) * 255, b = (lab[2] - .502f) * 255, strength = std::sqrt(a * a + b * b);
    if (strength <= 5 || strength >= 46) return 0;
    const float off = (std::atan2(b, a) * 57.29578f - 58) / 30;
    return std::exp(-off * off) * held((strength - 5) / 6) * held((46 - strength) / 12) * held((lab[0] - .5f) / .12f);
}

// the value that a share of the points lies under
float under(const Field &f, int channel, double share) {
    int count[1024]{};
    const int n = f.size();
    for (int i = 0; i < n; ++i) {
        const int at = int((f.v[i * 4 + channel] + 1) * 512);
        ++count[at < 0 ? 0 : at > 1023 ? 1023 : at];
    }
    int left = int(n * share);
    for (int i = 0; i < 1024; ++i)
        if ((left -= count[i]) < 0) return i / 512.f - 1;
    return 1;
}

// drops the islands of a mask that are smaller than n points, and with holes the small gaps in it too
void tidy(std::vector<char> &mask, int w, int n, bool holes) {
    const int size = int(mask.size());
    std::vector<char> seen(mask.size());
    std::vector<int> points(mask.size());
    char *const m = mask.data(), *const s = seen.data();
    int *const island = points.data();
    for (int start = 0; start < size; ++start) {
        if (s[start] || (!m[start] && !holes)) continue;
        const char kind = m[start];
        int found = 1;
        island[0] = start;
        s[start] = 1;
        for (int next = 0; next < found; ++next) {
            const int i = island[next], x = i % w;
            const int beside[] = {x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i - w, i + w};
            for (int side = 0; side < 4; ++side) {
                const int j = beside[side];
                if (j >= 0 && j < size && !s[j] && m[j] == kind) { s[j] = 1; island[found++] = j; }
            }
        }
        if (found < n) for (int i = 0; i < found; ++i) m[island[i]] = !kind;
    }
}

}

// crops round the most skin with fine dark detail, a face, else high in the middle
QImage Inker::cut(const QImage &picture, QSize size, double zoom) {
    const double whole = std::max(double(size.width()) / picture.width(), double(size.height()) / picture.height());
    QSizeF part = QSizeF(size) / (whole * std::max(1.0, zoom));
    Field f = fieldOf(picture.scaled(160, std::max(8, picture.height() * 160 / picture.width()), Qt::IgnoreAspectRatio, Qt::SmoothTransformation));
    toLab(f);
    Field soft = f;
    blur(soft, 1.6f);
    for (int i = 0; i < f.size(); ++i) {
        float *p = f.v + i * 4;
        const float warm = std::pow(skin(p), 1.5f);
        p[1] = std::max(0.f, soft.v[i * 4] - p[0]);
        p[0] = warm;
    }
    const double small = 160.0 / picture.width();
    blur(f, 2.f);
    const Field warm = f;
    for (int i = 0; i < f.size(); ++i) f.v[i * 4] *= .06f + held(f.v[i * 4 + 1] * 30);
    blur(f, float(std::max(5.0, std::min(part.width(), part.height()) * small * .3)));
    // a cover has its name low, whose letters look like eyes
    const float lift = picture.height() > picture.width() ? 1.1f : .35f;
    float most = 0;
    QPointF face(picture.width() * .5, picture.height() * .36);
    for (int i = 0; i < f.size(); ++i) {
        const float x = float(i % f.w) / f.w, y = float(i / f.w) / f.h;
        const float value = f.v[i * 4] * (1 - .45f * std::abs(x - .5f)) * (1 - lift * std::abs(y - .34f));
        if (value <= std::max(most, .012f)) continue;
        most = value;
        face = QPointF((i % f.w + .5) / small, (i / f.w + .5) / small);
    }
    // without a zoom the face fills the part, as far as skin reaches round its middle
    if (zoom <= 0 && most > 0) {
        std::array<double, 72> sum{}, points{};
        for (int i = 0; i < f.size(); ++i) {
            const int r = int(std::hypot(i % f.w + .5 - face.x() * small, i / f.w + .5 - face.y() * small));
            if (r < 72) { sum[r] += warm.v[i * 4]; ++points[r]; }
        }
        double thick = 0;
        int reach = 3;
        for (int r = 0; r + 2 < 72; ++r) {
            const double ring = (sum[r] + sum[r + 1] + sum[r + 2]) / std::max(1.0, points[r] + points[r + 1] + points[r + 2]);
            thick = std::max(thick, ring);
            if (r >= 3 && ring < thick * .45) break;
            reach = r + 1;
        }
        const double high = std::max(size.height() / 2.4, reach * 3.2 / small);
        part *= std::min(1.0, high / part.height());
    }
    const QPointF corner(std::clamp(face.x() - part.width() / 2, 0.0, std::max(0.0, picture.width() - part.width())),
                         std::clamp(face.y() - part.height() * .52, 0.0, std::max(0.0, picture.height() - part.height())));
    return picture.copy(QRectF(corner, part).toRect());
}

QImage Inker::draw(const QImage &picture, QSize size) {
    const int w = std::clamp(size.width() * 3 / 2, 480, 1400), h = std::max(8, w * size.height() / size.width()), n = w * h;
    Field flat = fieldOf(picture.scaled(w, h, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)), fine = flat;
    flatten(flat, 5, 4, 24, 7);
    flatten(fine, 1, 3, 24, 4);
    toLab(flat);
    toLab(fine, true);
    const float low = under(flat, 0, .01), span = std::max(.35f, under(flat, 0, .98) - low);

    // flat keeps light, both colours and the finer light; tone skin, light and light less colour
    Field tone(w, h), way(w, h);
    for (int i = 0; i < n; ++i) {
        float *p = flat.v + i * 4, *t = tone.v + i * 4;
        t[0] = skin(p);
        p[3] = held((fine.v[i * 4] - low) / span);
        p[0] = held((p[0] - low) / span);
        t[1] = p[0];
        const float a = p[1] - .502f, b = p[2] - .502f;
        t[2] = p[0] - std::sqrt(a * a + b * b) * 1.2f;
        way.v[i * 4] = p[3];
    }
    fine = Field(0, 0);
    blur(tone, 1.8f);
    Field broad = tone;
    blur(broad, 2.524f);
    const auto skinAt = [&broad](int i) { return held(broad.v[i * 4] * 1.7f); };

    // the structure tensor, or smoothed squared slope, which tells the way edges run
    blur(way, 1);
    Field slope(w, h);
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            const int l = (x ? x - 1 : x) * 4, m = x * 4, r = (x < w - 1 ? x + 1 : x) * 4;
            const float *a = way.row(y - 1), *b = way.row(y), *c = way.row(y + 1);
            const float gx = a[r] + 2 * b[r] + c[r] - a[l] - 2 * b[l] - c[l], gy = c[l] + 2 * c[m] + c[r] - a[l] - 2 * a[m] - a[r];
            float *p = slope.v + (size_t(y) * w + x) * 4;
            p[0] = gx * gx;
            p[1] = gx * gy;
            p[2] = gy * gy;
        }
    blur(slope, 2.6f);

    // difference of Gaussians across the edge direction
    constexpr int kAcross = 6, kSpan = 2 * kAcross + 1;
    __m128 narrow[kSpan], wide[kSpan];
    alignas(16) float offset[kSpan + 3]{}, partX[kSpan + 3], partY[kSpan + 3];
    alignas(16) int from[kSpan + 3];
    float sums[4]{}, wideSums[4]{};
    for (int i = 0; i < kSpan; ++i) {
        offset[i] = float(i - kAcross);
        const float a = bell(offset[i], 1.3f), b = bell(offset[i], 1.3f * 1.6f), c = bell(offset[i], 1.15f), d = bell(offset[i], 1.15f * 1.6f);
        narrow[i] = _mm_setr_ps(a, a, a, c);
        wide[i] = _mm_setr_ps(b, b, b, d);
        sums[0] += a; wideSums[0] += b; sums[3] += c; wideSums[3] += d;
    }
    const __m128 share = _mm_setr_ps(1 / sums[0], 1 / sums[0], 1 / sums[0], 1 / sums[3]);
    const __m128 wideShare = _mm_setr_ps(1 / wideSums[0], 1 / wideSums[0], 1 / wideSums[0], .985f / wideSums[3]);
    const __m128 tiny = _mm_set1_ps(1e-20f), row = _mm_set1_ps(float(w)), right = _mm_set1_ps(w - 1.001f), bottom = _mm_set1_ps(h - 1.001f);
    std::vector<float> glints(n), lines(n), ways(size_t(w + 3) * 2);
    float *const glint = glints.data(), *const line = lines.data(), *const wayX = ways.data(), *const wayY = wayX + w + 3;
    for (int y = 0, i = 0; y < h; ++y) {
        const float *s = slope.row(y);
        for (int x = 0; x < w; x += 4, s += 16) {
            __m128 e = _mm_loadu_ps(s), f = _mm_loadu_ps(s + 4), g = _mm_loadu_ps(s + 8), rest = _mm_loadu_ps(s + 12);
            _MM_TRANSPOSE4_PS(e, f, g, rest);
            const __m128 apart = _mm_sub_ps(e, g), twice = _mm_add_ps(f, f);
            const __m128 turn = _mm_div_ps(_mm_add_ps(apart, tiny), _mm_add_ps(_mm_sqrt_ps(_mm_add_ps(_mm_mul_ps(apart, apart), _mm_mul_ps(twice, twice))), tiny));
            const __m128 sine = _mm_sqrt_ps(_mm_max_ps(_mm_mul_ps(_mm_sub_ps(kOne, turn), kHalf), _mm_setzero_ps()));
            _mm_storeu_ps(wayX + x, _mm_xor_ps(sine, _mm_andnot_ps(twice, kSign)));
            _mm_storeu_ps(wayY + x, _mm_sqrt_ps(_mm_max_ps(_mm_mul_ps(_mm_add_ps(kOne, turn), kHalf), _mm_setzero_ps())));
        }
        for (int x = 0; x < w; ++x, ++i) {
            const __m128 tx = _mm_set1_ps(wayX[x]), ty = _mm_set1_ps(wayY[x]), hereX = _mm_set1_ps(float(x)), hereY = _mm_set1_ps(float(y));
            for (int k = 0; k < kSpan; k += 4) {
                const __m128 far_ = _mm_load_ps(offset + k), px = within(_mm_sub_ps(hereX, _mm_mul_ps(ty, far_)), right), py = within(_mm_add_ps(hereY, _mm_mul_ps(tx, far_)), bottom);
                const __m128 ix = whole(px), iy = whole(py);
                _mm_store_ps(partX + k, _mm_sub_ps(px, ix));
                _mm_store_ps(partY + k, _mm_sub_ps(py, iy));
                _mm_store_si128(reinterpret_cast<__m128i *>(from + k), _mm_cvttps_epi32(_mm_add_ps(_mm_mul_ps(iy, row), ix)));
            }
            __m128 a = _mm_setzero_ps(), b = a;
            for (int k = 0; k < kSpan; ++k) {
                const float *p = flat.v + size_t(from[k]) * 4, *q = p + size_t(w) * 4;
                const __m128 fx = _mm_load1_ps(partX + k), fy = _mm_load1_ps(partY + k), over = _mm_loadu_ps(p), below = _mm_loadu_ps(q);
                const __m128 upper = _mm_add_ps(over, _mm_mul_ps(_mm_sub_ps(_mm_loadu_ps(p + 4), over), fx)), lower = _mm_add_ps(below, _mm_mul_ps(_mm_sub_ps(_mm_loadu_ps(q + 4), below), fx));
                const __m128 v = _mm_add_ps(upper, _mm_mul_ps(_mm_sub_ps(lower, upper), fy));
                a = _mm_add_ps(a, _mm_mul_ps(v, narrow[k]));
                b = _mm_add_ps(b, _mm_mul_ps(v, wide[k]));
            }
            alignas(16) float d[4];
            _mm_store_ps(d, _mm_sub_ps(_mm_mul_ps(a, share), _mm_mul_ps(b, wideShare)));
            glint[i] = d[0];
            float *p = way.v + size_t(i) * 4;
            p[0] = wayX[x];
            p[1] = wayY[x];
            const float strange = .012f - (std::abs(d[1]) > std::abs(d[2]) ? std::abs(d[1]) : std::abs(d[2])) * 1.1f;
            p[2] = d[3] < strange ? d[3] : strange;
        }
    }
    slope = Field(0, 0);

    // then smoothed along it, or a line would be a row of crumbs
    constexpr int kAlong = 8;
    __m128 nearer[kAlong + 1];
    float all = 1;
    for (int k = 1; k <= kAlong; ++k) { all += 2 * bell(float(k), 3.6f); nearer[k] = _mm_set1_ps(bell(float(k), 3.6f)); }
    std::vector<char> strong(n), slight(n), solid(n), middle(n);
    char *const thick = strong.data(), *const thin = slight.data(), *const blacks = solid.data(), *const dotted = middle.data();
    const float *const waysOf = way.v;
    const auto four = [waysOf](const int *at, __m128 &a, __m128 &b, __m128 &c) {
        a = _mm_loadu_ps(waysOf + size_t(at[0]) * 4);
        b = _mm_loadu_ps(waysOf + size_t(at[1]) * 4);
        c = _mm_loadu_ps(waysOf + size_t(at[2]) * 4);
        __m128 d = _mm_loadu_ps(waysOf + size_t(at[3]) * 4);
        _MM_TRANSPOSE4_PS(a, b, c, d);
    };
    for (int y = 0; y < h; ++y)
        for (int next = 0; next < w; next += 4) {
            const int x = std::min(next, w - 4), i = y * w + x;
            alignas(16) int at[4]{i, i + 1, i + 2, i + 3};
            __m128 tx, ty, sum;
            four(at, tx, ty, sum);
            for (int side = 0; side < 2; ++side) {
                const __m128 turned = side ? kSign : _mm_setzero_ps();
                __m128 px = _mm_xor_ps(tx, turned), py = _mm_xor_ps(ty, turned), a, b, c;
                __m128 fx = _mm_setr_ps(float(x), x + 1.f, x + 2.f, x + 3.f), fy = _mm_set1_ps(float(y));
                for (int k = 1; k <= kAlong; ++k) {
                    fx = _mm_add_ps(fx, px);
                    fy = _mm_add_ps(fy, py);
                    const __m128 ix = whole(_mm_add_ps(within(fx, right), kHalf)), iy = whole(_mm_add_ps(within(fy, bottom), kHalf));
                    _mm_store_si128(reinterpret_cast<__m128i *>(at), _mm_cvttps_epi32(_mm_add_ps(_mm_mul_ps(iy, row), ix)));
                    four(at, a, b, c);
                    const __m128 back = _mm_and_ps(_mm_add_ps(_mm_mul_ps(a, px), _mm_mul_ps(b, py)), kSign);
                    px = _mm_xor_ps(a, back);
                    py = _mm_xor_ps(b, back);
                    sum = _mm_add_ps(sum, _mm_mul_ps(c, nearer[k]));
                }
            }
            alignas(16) float mean[4];
            _mm_store_ps(mean, sum);
            for (int k = 0; k < 4; ++k) {
                const float dip = (mean[k] / all - .001f - .0016f * skinAt(i + k)) * 220;
                line[i + k] = dip < 0 ? 1 - held(1 + std::tanh(dip)) : 0;
                thick[i + k] = thin[i + k] = line[i + k] > .5f;
            }
        }
    tidy(strong, w, 70, false);
    tidy(slight, w, 18, false);

    const float dark = std::clamp(under(tone, 1, .23), .012f, .27f), light = std::clamp(under(broad, 2, .7), .34f, .92f);
    for (int i = 0; i < n; ++i) {
        const float shade = tone.v[i * 4 + 1], bare = skinAt(i);
        blacks[i] = shade < dark && bare < .6f;
        dotted[i] = broad.v[i * 4 + 2] < light && shade >= dark && bare < .35f;
    }
    tidy(solid, w, n / 1800, true);
    tidy(middle, w, n / 700, true);
    for (int i = 0; i < n; ++i) {
        tone.v[i * 4] = blacks[i];
        tone.v[i * 4 + 1] = dotted[i];
    }
    blur(tone, 1.1f);
    QImage image(w, h, QImage::Format_RGB32);
    QRgb *out = reinterpret_cast<QRgb *>(image.bits());
    for (int i = 0; i < n; ++i) {
        const float drawn = thick[i] || (thin[i] && skinAt(i) > .35f) ? line[i] : 0;
        const float black = held((tone.v[i * 4] - .5f) * 3 + .5f);
        // a light line in a black keeps hair and folds readable
        const float ink = held((drawn > black ? drawn : black) - held((glint[i] - .012f) * 90) * black * .9f);
        out[i] = qRgb(int(ink * 255), int(held((tone.v[i * 4 + 1] - .5f) * 4 + .5f) * 255), int(drawn * 255));
    }
    // crisp again after the scaling, and in sixteen steps, which halves what it takes on disk
    image = image.scaled(size, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
    const auto step = [](int value) { return (std::clamp(value, 0, 255) + 8) / 17 * 17; };
    QRgb *p = reinterpret_cast<QRgb *>(image.bits());
    for (int i = 0; i < image.width() * image.height(); ++i)
        p[i] = qRgb(step((qRed(p[i]) - 128) * 3 / 2 + 133), step(qGreen(p[i])), step(qBlue(p[i])));
    return image;
}

#ifdef _DEBUG
#pragma optimize("", on)
#pragma runtime_checks("", restore)
#endif

namespace {

// web pictures are fetched as covers are, sharing their copies on disk
QByteArray fetch(const QUrl &address, QNetworkAccessManager &web, const std::function<bool()> &given) {
    if (address.isLocalFile() || address.scheme() == QLatin1String("qrc")) {
        QFile file(address.isLocalFile() ? address.toLocalFile() : QLatin1Char(':') + address.path());
        return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
    }
    QNetworkRequest request(address);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::PreferCache);
    request.setTransferTimeout(30000);
    const std::unique_ptr<QNetworkReply> reply(web.get(request));
    QEventLoop loop;
    QTimer look;
    QObject::connect(reply.get(), &QNetworkReply::finished, &loop, &QEventLoop::quit);
    QObject::connect(&look, &QTimer::timeout, &loop, [&] { if (given()) loop.quit(); });
    look.start(200);
    if (!reply->isFinished()) loop.exec();
    return reply->isFinished() && reply->error() == QNetworkReply::NoError ? reply->readAll() : QByteArray();
}

class InkerResponse : public QQuickImageResponse, public QRunnable {
public:
    InkerResponse(const QString &id, QThreadPool &drawings, std::shared_ptr<std::atomic_bool> over)
        : m_id(id), m_ink(id.startsWith(QLatin1String("draw/"))), m_drawings(drawings), m_over(std::move(over)) {
        const QStringList shape = id.section(QLatin1Char('/'), 1, 1).split(QLatin1Char('x'));
        m_size = QSize(shape.value(0).toInt(), shape.value(1).toInt());
        m_kept.setUrl(QUrl(QStringLiteral("ink:") + id));
        // the disk cache throws away an entry without these headers
        m_kept.setRawHeaders({{"Content-Type", "image/webp"}});
        setAutoDelete(false);
    }
    void cancel() override { m_cancelled = true; }
    QQuickTextureFactory *textureFactory() const override { return QQuickTextureFactory::textureFactoryForImage(m_image); }
    QString errorString() const override { return m_image.isNull() ? QStringLiteral("No picture at ") + m_id : QString(); }
    // runs in the fetch pool then the drawing pool; once handed on or finished it may be deleted
    void run() override {
        if (!m_bytes.isEmpty()) draw();
        else if (load()) return m_drawings.start(this);
        // its own thread may delete it while a signal sent from here is still under way
        QMetaObject::invokeMethod(this, &QQuickImageResponse::finished, Qt::QueuedConnection);
    }

private:
    bool given() const { return m_cancelled || *m_over; }
    bool load() {
        if (given() || m_size.isEmpty()) return false;
        const std::unique_ptr<QNetworkAccessManager> web(imageNetworkFactory()->create(nullptr));
        if (m_ink)
            if (const std::unique_ptr<QIODevice> kept(web->cache()->data(m_kept.url())); kept && m_image.load(kept.get(), "WEBP")) return false;
        m_bytes = fetch(QUrl(QUrl::fromPercentEncoding(m_id.section(QLatin1Char('/'), 3).toUtf8())), *web, [this] { return given(); });
        return !m_bytes.isEmpty();
    }
    void draw() {
        QBuffer buffer(&m_bytes);
        QImage picture = QImageReader(&buffer).read();
        if (given() || picture.isNull()) return;
        picture = Inker::cut(picture, m_size, m_id.section(QLatin1Char('/'), 2, 2).toDouble());
        m_image = m_ink ? Inker::draw(picture, m_size) : picture.width() > m_size.width() ? picture.scaledToWidth(m_size.width(), Qt::SmoothTransformation) : picture;
        // once no other picture waits, and without loss
        if (m_ink) m_drawings.start([image = m_image, kept = m_kept, over = m_over] {
            if (*over) return;
            const std::unique_ptr<QNetworkAccessManager> shelf(imageNetworkFactory()->create(nullptr));
            if (QIODevice *file = shelf->cache()->prepare(kept)) {
                image.save(file, "WEBP", 100);
                shelf->cache()->insert(file);
            }
        }, -1);
    }

    const QString m_id;
    const bool m_ink;
    QSize m_size;
    QNetworkCacheMetaData m_kept;
    QThreadPool &m_drawings;
    const std::shared_ptr<std::atomic_bool> m_over;
    std::atomic_bool m_cancelled = false;
    QByteArray m_bytes;
    QImage m_image;
};

}

Inker::Inker() {
    m_fetches.setMaxThreadCount(16);
    m_drawings.setMaxThreadCount(std::clamp(QThread::idealThreadCount() / 4, 2, 6));
}

Inker::~Inker() {
    *m_over = true;
    m_fetches.waitForDone();
}

QQuickImageResponse *Inker::requestImageResponse(const QString &id, const QSize &) {
    auto *response = new InkerResponse(id, m_drawings, m_over);
    m_fetches.start(response);
    return response;
}
