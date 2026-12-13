// Screenery's print studio. Coordinates are in 1600 x 1000 paper space.
// First expose the sky and successive mountain ranges, then lay down ink.
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <random>
#include <string>
#include <vector>
using namespace std;
using P = CGPoint;
using Ink = unsigned;
CGContextRef c;
int scene, W, H;
double S;
mt19937 rng;
double rnd(double a = 0, double b = 1) {
  return a + (b - a) * rng() / 4294967296.;
}
double sat(double a) { return clamp(a, 0., 1.); }
double smooth(double a) {
  a = sat(a);
  return a * a * (3 - 2 * a);
}
double hash2(int i, int j) {
  unsigned x = unsigned(i) * 16305347u + unsigned(j) * 396661u;
  x = (x ^ (x >> 16)) * 0x7feb352du;
  x = (x ^ (x >> 15)) * 0x846ca68bu;
  return (x ^ (x >> 16)) / 4294967296.;
}
double noise(double x, double y) {
  int i = floor(x), j = floor(y);
  double u = smooth(x - i), v = smooth(y - j);
  return (1 - v) * ((1 - u) * hash2(i, j) + u * hash2(i + 1, j)) +
         v * ((1 - u) * hash2(i, j + 1) + u * hash2(i + 1, j + 1));
}
double fb(double x, double y, int n = 7) {
  double a = .52, z = 0;
  for (int i = 0; i < n; i++) {
    z += a * noise(x, y);
    a *= .51;
    double t = x;
    x = 1.79 * x + .99 * y + 32;
    y = 1.79 * y - .99 * t + 46;
  }
  return z;
}
struct RGB {
  double r, g, b;
  RGB(Ink h) : r(h >> 16), g((h >> 8) & 255), b(h & 255) {}
  RGB(double a, double b, double c) : r(a), g(b), b(c) {}
  RGB operator+(double a) const { return {r + a, g + a, b + a}; }
  Ink hex() const {
    return (int(clamp(r, 0., 255.)) << 16) + (int(clamp(g, 0., 255.)) << 8) +
           int(clamp(b, 0., 255.));
  }
};
RGB mix(RGB x, RGB y, double t) {
  t = sat(t);
  return {x.r + t * (y.r - x.r), x.g + t * (y.g - x.g), x.b + t * (y.b - x.b)};
}
void fill(RGB a, double alpha = 1) {
  CGContextSetRGBFillColor(c, a.r / 255, a.g / 255, a.b / 255, alpha);
}
void dot(double x, double y, double w, double h, RGB a, double alpha = 1) {
  fill(a, alpha);
  CGContextFillEllipseInRect(c, CGRectMake(x - w, y - h, w * 2, h * 2));
}
void rect(double x, double y, double w, double h, RGB a, double alpha = 1) {
  fill(a, alpha);
  CGContextFillRect(c, CGRectMake(x, y, w, h));
}
void line(P p, P q, double w, RGB a, double alpha = 1) {
  CGContextSetRGBStrokeColor(c, a.r / 255, a.g / 255, a.b / 255, alpha);
  CGContextSetLineWidth(c, w);
  P pts[] = {p, q};
  CGContextStrokeLineSegments(c, pts, 2);
}
void poly(initializer_list<P> pts, RGB a, double alpha = 1) {
  fill(a, alpha);
  CGContextAddLines(c, pts.begin(), pts.size());
  CGContextClosePath(c);
  CGContextFillPath(c);
}
void curve(P p, P a, P b, P q, double w, RGB col, double alpha = 1) {
  CGContextSetRGBStrokeColor(c, col.r / 255, col.g / 255, col.b / 255, alpha);
  CGContextSetLineWidth(c, w);
  CGContextMoveToPoint(c, p.x, p.y);
  CGContextAddCurveToPoint(c, a.x, a.y, b.x, b.y, q.x, q.y);
  CGContextStrokePath(c);
}
void glow(double x, double y, double r, RGB a, double alpha = 1) {
  auto space = CGColorSpaceCreateDeviceRGB();
  CGFloat comps[] = {a.r / 255, a.g / 255, a.b / 255, alpha,
                     a.r / 255, a.g / 255, a.b / 255, alpha * .27,
                     a.r / 255, a.g / 255, a.b / 255, 0};
  CGFloat at[] = {0, .36, 1};
  auto g = CGGradientCreateWithColorComponents(space, comps, at, 3);
  CGContextDrawRadialGradient(c, g, {x, y}, 0, {x, y}, r, 0);
  CGGradientRelease(g);
  CGColorSpaceRelease(space);
}
struct Palette {
  Ink zenith, horizon, light, cloud, far, near, mist;
  double x, y, r;
};
Palette paints[] = {{0x374d89, 0xffdad2, 0xfff5cf, 0xffafae, 0x99739a, 0x302744,
                     0xffcad0, 1070, 368, 78},
                    {0x080e27, 0x7bb2bc, 0xfff3d4, 0x477193, 0x376182, 0x071324,
                     0x65959f, 538, 226, 83},
                    {0x49868a, 0xfff3cd, 0xff8a58, 0xfde7b9, 0x829b91, 0x07383e,
                     0xe5e9cf, 608, 257, 62},
                    {0x331b3f, 0xff7042, 0xffe89f, 0xfe5941, 0x90394a, 0x21182c,
                     0xff9452, 945, 405, 206}};
unsigned char *pixel(int x, int y) {
  return (unsigned char *)CGBitmapContextGetData(c) + 4 * (y * W + x);
}
void put(unsigned char *p, RGB a) {
  auto h = a.hex();
  p[0] = h >> 16;
  p[1] = h >> 8;
  p[2] = h;
  p[3] = 255;
}
RGB get(unsigned char *p) { return {double(p[0]), double(p[1]), double(p[2])}; }
void sky() {
  auto p = paints[scene];
  for (int j = 0; j < H; j++) {
    auto row = pixel(0, j);
    for (int i = 0; i < W; i++) {
      double x = i / S, y = j / S, d = hypot(x - p.x, y - p.y);
      double f = fb(x / 380, scene * 17 + y / 180, 4);
      double cloud = fb(x / 360 + f * .6, y / 83 + f * 1.4 + scene * 3);
      RGB a = mix(p.zenith, p.horizon, sat(y / 610 + .19 * f));
      a = mix(a, scene == 1 ? 0x6ab6e7 : 0xffb76d,
              exp(-d / 319) * (scene == 2 ? .27 : .94));
      if (d < p.r)
        a = mix(a, p.light, sat((p.r - d) * S));
      double w = smooth((cloud - .46) * 4.3);
      a = mix(a, mix(p.cloud, p.zenith, smooth((cloud - .58) * 4) * .74),
              w * (scene == 2   ? .37
                   : scene == 1 ? .61
                                : .84));
      put(row + i * 4, a);
    }
  }
  if (scene == 1)
    for (int k = 0; k < 550; k++)
      dot(rnd(0, 1600), rnd(0, 355), rnd(.2, 1), .7, 0xfffdee, rnd(.1, .7));
}
// Atmospheric depth, broken ridgelines, gullies and exposed rock strata.
void ranges() {
  auto p = paints[scene];
  int n = scene == 2 ? 6 : 5;
  for (int l = 0; l < n; l++) {
    double depth = l / (n - 1.), seed = 9.1 * l + scene * 25;
    vector<double> path(W);
    for (int i = 0; i < W; i++) {
      double x = i / S;
      double h = fb(x / 380, seed, 9);
      double z = 490 + depth * 260 - (h - .32) * 360 -
                 abs(x - 800) * (.12 + .17 * depth);
      if (scene == 3)
        z += 100;
      if (scene == 0) {
        z += l == 0 ? 64 : 149;
        if (l == 0)
          z = min(z, 283 + abs(x - 942) * .64 + (h - .5) * 72);
      }
      if (scene == 2) {
        double t = noise(x / 202 + seed, seed + 1.8);
        z = 650 + depth * 280 - 310 * smooth((t - .32) * 2.6) - 260 * (h - .4) +
            34 * (fb(x / 31, seed + 12) - .5);
        if (l >= 3)
          z += 220 * exp(-pow((x - 780) / 365, 2));
        if (l == 5)
          z -= 326 * smooth((x - 998) / 145) * smooth((1480 - x) / 170);
      }
      path[i] = z;
    }
    for (int j = 0; j < H; j++) {
      double y = j / S;
      auto row = pixel(0, j);
      for (int i = 0; i < W; i++) {
        double x = i / S, b = y - path[i];
        if (b < 0)
          continue;
        double side = scene == 2 ? 1. : tanh((x - p.x) / 90);
        double offset = side * (b * .45 + 12) * S;
        double slope = path[clamp(i - int(offset), 0, W - 1)] - path[i];
        double rock = fb((x - side * b * .16) / 43, y / 113 + seed, 5);
        double mottle = fb(x / 155 + seed, y / 49, 5);
        double rim = sat(slope / (b + 20) * 1.6 + rock * .91 - .22);
        RGB a = mix(p.far, p.near, depth);
        a = mix(a, p.horizon,
                rim * (scene == 2 ? .27 : .15) + .08 * (mottle - .5));
        if (scene == 0 && l == 0 && path[i] < 411 &&
            b < max(0., 401 - y) * (.28 + rock * 1.55))
          a = mix(0x9782ad, 0xffeee1, .14 + rim * .85);
        double fog =
            smooth((b + 105 * (mottle - .5)) / (scene == 2 ? 420 : 216));
        a = mix(a, p.mist, fog * (.87 - .36 * depth));
        put(row + i * 4, a + (rock - .5) * (scene == 2 ? 39 : 18));
      }
    }
  }
}
void pine(double x, double y, double h, RGB a) {
  double lean = rnd(-.09, .09) * h;
  poly({{x - h * .015, y}, {x + lean, y - h}, {x + h * .015, y}}, a);
  for (double q = .02; q < .91; q += rnd(.012, .035)) {
    double u = x + lean * (1 - q), v = y - h * (1 - q),
           r = h * (.009 + q * .17) * rnd(.5, 1.24);
    for (double s : {-1., 1.}) {
      double dx = s * r * rnd(.57, 1.25);
      poly(
          {{u, v - r * .43}, {u + dx, v + r * rnd(.19, .68)}, {u, v + r * .19}},
          a);
      for (int k = 0; k < 6; k++) {
        double tx = rnd(0, 1), xx = u + dx * tx, yy = v + r * (tx * .64 - .2);
        line({xx, yy}, {xx + dx * .22, yy + r * rnd(.04, .33)}, r * .094, a);
      }
    }
  }
}
void pagoda(double x, double y, double r, int floors, Ink ink) {
  CGContextSaveGState(c);
  CGContextTranslateCTM(c, x, y);
  CGContextScaleCTM(c, r, r);
  for (int i = 0; i < floors; i++) {
    double w = 133 - i * 12, v = -i * 83.;
    RGB red = scene == 2 ? 0x4c3a2b : 0x963227;
    rect(-w * .64, v - 94, w * 1.28, 95, ink);
    for (int j = -4; j <= 4; j++) {
      double u = j * w * .13;
      rect(u - w * .056, v - 61, w * .112, 45, red);
      rect(u - w * .049, v - 53, w * .098, 33, 0xffad53, rnd(.5, 1));
      for (int k = -1; k <= 1; k++)
        line({u + k * w * .028, v - 54}, {u + k * w * .028, v - 19}, 1.5, ink);
      for (double k : {-45., -28.})
        line({u - w * .05, v + k}, {u + w * .05, v + k}, 1.2, ink);
    }
    for (double s : {-1., 1.}) {
      line({0, v}, {s * w * .85, v}, 9, ink);
      line({0, v - 21}, {s * w * .84, v - 21}, 4, red);
      for (int k = 0; k < 13; k++)
        line({s * k * w * .067, v - 23}, {s * k * w * .067, v}, 2.8, red);
      for (int k = 0; k < 4; k++)
        line({0, v - 61 - k * 5}, {s * w * (.7 + k * .087), v - 62 - k * 7}, 5,
             red);
      double top = i == floors - 1 ? 54 : 28;
      for (double t = 0; t <= 1; t += .009) {
        double m = w * 1.14 * t,
               h = v - 85 - top * pow(1 - t, 2) - 21 * pow(t, 7);
        line({s * m, h}, {s * m, v - 73 - 21 * pow(t, 7)}, 2.9, ink);
        if (int(t * 110) % 4 == 0)
          line({s * m, h}, {s * m * 1.02, v - 74 - 21 * pow(t, 7)}, 1.4,
               0x55727b, .56);
        dot(s * m, h, 1.7, 1.2, 0xb2ab93, .8);
      }
      curve({0, v - 74}, {s * w * .4, v - 69}, {s * w, v - 69},
            {s * w * 1.19, v - 106}, 4, ink);
      line({s * w * 1.07, v - 90}, {s * w * 1.07, v - 66}, 1.6, ink);
      dot(s * w * 1.07, v - 66, 3, 5, 0xfeb54c);
    }
    glow(0, v - 39, w * .9, 0xff782d, .26);
  }
  double v = -83. * (floors - 1) - 136;
  line({0, v}, {0, v - 74}, 4, ink);
  for (int i = 0; i < 8; i++)
    dot(0, v - 6 * i, 11 - i, 3, ink);
  CGContextRestoreGState(c);
}
void reflect(int water) {
  CGContextFlush(c);
  for (int j = H - 1; j >= water * S; j--) {
    double v = j / S - water;
    auto row = pixel(0, j);
    for (int i = 0; i < W; i++) {
      double x = i / S;
      double a = fb(x / 60, j / S * .66, 4);
      int y = clamp(int((water - v * .86 + (a - .5) * (.18 * v + 13)) * S), 0,
                    int(water * S) - 1);
      RGB col = get(pixel(i, y));
      col = mix(col, scene == 0 ? 0x51345f : 0x071a2a, .21 + .002 * v);
      put(row + 4 * i, col + (a - .5) * 23);
    }
  }
}
void blossom(double x, double y, double size, double angle, double w, int n) {
  double u = x + size * cos(angle), v = y + size * sin(angle);
  double m = rnd(-.25, .27) * size;
  RGB ink = 0x28152e;
  poly({{x - w * sin(angle), y + w * cos(angle)},
        {u - w * .7 * sin(angle), v + w * .7 * cos(angle)},
        {u + w * .7 * sin(angle), v - w * .7 * cos(angle)},
        {x + w * sin(angle), y - w * cos(angle)}},
       ink);
  curve({x, y}, {x + size * .22 * cos(angle), y + m},
        {u - size * .2 * cos(angle), v}, {u, v}, w * .7, ink);
  line({x + w * .63 * sin(angle), y - w * .63 * cos(angle)}, {u, v}, w * .18,
       0xb04356, .53);
  if (n > 0) {
    if (n < 5 && rnd() < .92)
      blossom(x + (u - x) * .54, y + (v - y) * .54, 28, angle + rnd(-1.9, 1.9),
              3, 0);
    for (double d : {-.45, .02, .52})
      blossom(u, v, size * rnd(.61, .8), angle + d + rnd(-.32, .32),
              w * rnd(.46, .72), n - 1);
  } else {
    double r = rnd(14, 47);
    for (int i = 0; i < 145; i++) {
      double b = rnd(0, 6.28), t = r * sqrt(rnd()), xx = u + t * cos(b),
             yy = v + t * sin(b) * .65;
      RGB col =
          mix(0x8e2453, 0xff92af, .58 + (v - yy) / r * .95 + rnd(-.48, .41));
      if (rnd() < .23)
        col = mix(col, 0xffede2, rnd(.32, 1));
      dot(xx, yy, rnd(1, 5), rnd(1, 4), col, rnd(.55, 1));
    }
  }
}
void sakura() {
  for (int i = 0; i < 180; i++) {
    double x = rnd(0, 1600), edge = pow(abs(x - 910) / 820, 3);
    pine(x, 663 - edge * 64, rnd(20, 51) + 95 * edge, 0x453052);
  }
  // Torii on the far shore
  for (double x : {674., 782.}) {
    line({x, 669}, {x + (728 - x) * .14, 539}, 12, 0x832339);
    rect(x - 9, 640, 18, 27, 0x302039);
  }
  rect(646, 562, 165, 8, 0x902539);
  rect(722, 532, 12, 35, 0x832339);
  curve({619, 519}, {655, 537}, {800, 537}, {837, 519}, 16, 0x322039);
  curve({633, 531}, {670, 546}, {790, 546}, {823, 531}, 8, 0xbf3945);
  reflect(660);
  blossom(-159, 776, 313, -1.04, 45, 5);
  blossom(-98, 153, 312, -.15, 36, 5);
  blossom(1722, 564, 254, -1.99, 36, 4);
  blossom(1679, 188, 188, -2.98, 26, 4);
  for (int i = 0; i < 630; i++) {
    double x = rnd(0, 1600), v = rnd(668, 1000);
    if (noise(x / 143, v / 39) > .42)
      dot(x, v, rnd(1, 6), rnd(.4, 1.6), 0xffacc0, .79);
  }
}
void temple() {
  for (int l = 0; l < 3; l++)
    for (int i = 0; i < 135; i++) {
      double x = rnd(0, 1600);
      pine(x, 643 + l * 25, rnd(80, 233) + abs(x - 860) * .23,
           mix(0x203651, 0x071527, l * .44));
    }
  pagoda(661, 673, .47, 2, 0x0e1321);
  pagoda(1145, 671, .64, 2, 0x0e1321);
  pagoda(913, 674, 1.03, 4, 0x0c101f);
  rect(0, 674, 1600, 47, 0x071022);
  for (int i = 0; i < 9; i++)
    rect(826 - i * 5, 675 + i * 5, 174 + i * 10, 2, 0xf89760, .46);
  for (double x : {455., 595., 730., 1094., 1253., 1394.}) {
    rect(x - 4, 628, 8, 88, 0x171622);
    rect(x - 18, 624, 36, 5, 0x140e1b);
    glow(x, 645, 69, 0xff6121, .88);
    dot(x, 645, 11, 17, 0xffb333);
    dot(x, 645, 6, 13, 0xfff3ad);
  }
  for (int i = 0; i < 800; i++)
    dot(rnd(0, 1600), rnd(714, 735), rnd(3, 26), rnd(1, 8),
        mix(0x041121, 0x113039, rnd()));
  reflect(733);
  for (int i = 0; i < 28; i++) {
    double x = i % 2 ? rnd(-90, 297) : rnd(1360, 1620);
    pine(x, rnd(734, 1040), rnd(652, 1440), 0x040917);
  }
  glow(894, 556, 363, 0xff7334, .17);
}
void kingdom() {
  for (int i = 0; i < 83; i++) {
    double x = rnd(1044, 1400), y = 515 + abs(1221 - x) * .48;
    RGB cliff = mix(0x0e3034, 0x214c43, rnd());
    poly({{x - 43, y + 41},
          {x + 13, y - 12},
          {x + 40, y + 26},
          {x + 34, 1000},
          {x - 72, 1000}},
         cliff);
    pine(x, y, rnd(28, 106), 0x1a413a);
  }
  pagoda(1182, 509, .51, 3, 0x132e29);
  for (int i = 0; i < 800; i++) {
    double x = rnd(1087, 1415), y = rnd(562, 994);
    line({x, y}, {x + rnd(-8, 6), y + rnd(0, 100)}, rnd(.5, 6), 0x092f35, .23);
  }
  for (int i = 0; i < 92; i++) {
    double x = rnd(1093, 1143);
    curve({x, 583 + rnd(-5, 10)}, {x - 23, 609}, {x - 20, 755},
          {x - 30 + rnd(-12, 22), 991}, rnd(.5, 3), 0xdeeee2, rnd(.1, .48));
  }
  glow(1005, 924, 396, 0xd7edd6, .93);
  for (int i = 0; i < 150; i++) {
    double x = rnd(0, 410), y = 694 + x * .67 + rnd(-48, 50);
    dot(x, y + 135, 72, 165, 0x072a2e);
    pine(x, y, rnd(80, 270), 0x082f31);
  }
  for (int i = 0; i < 14; i++) {
    double x = rnd(550, 903), y = 514 - .33 * (x - 605) + rnd(-41, 41),
           r = rnd(4, 13);
    curve({x - r, y - r * .33}, {x - r * .45, y - r * .27}, {x, y + r * .15},
          {x, y + r * .3}, 1.8, 0x18302a);
    curve({x, y + r * .3}, {x + r * .52, y - r * .63},
          {x + r * .74, y - r * .71}, {x + r * 1.2, y - r * .73}, 1.6,
          0x18302a);
  }
}
void summit() {
  for (int i = 0; i < 440; i++) {
    double x = rnd(0, 1600),
           y = 715 + abs(x - 755) * .41 + 65 * (fb(x / 190, 42) - .5);
    double r = rnd(5, 62);
    poly({{x - r, y + r * .4},
          {x, y},
          {x + r, y + 7},
          {x + r, 1040},
          {x - r, 1040}},
         0x130f20);
    line({x, y}, {x + r, y + 7}, 2, 0x883035, .63);
    for (int k = 0; k < 16; k++) {
      double a = x + rnd(-30, 30), b = y + rnd(0, 50), h = rnd(6, 88);
      curve({a, b}, {a, b - h * .58}, {a - h * .46, b - h * .95},
            {a - h * .92, b - h}, rnd(.55, 2),
            mix(0x120e20, 0xb44332, rnd(0, .43)));
    }
  }
  Ink dark = 0x100d1b;
  // Backlit traveller. The trailing scarf is a separate animated ribbon.
  poly({{717, 726},
        {740, 610},
        {812, 613},
        {840, 728},
        {816, 726},
        {783, 656},
        {767, 650},
        {742, 737}},
       dark);
  poly({{701, 736}, {739, 718}, {741, 738}}, dark);
  poly({{822, 717}, {863, 731}, {815, 732}}, dark);
  poly({{761, 427},
        {797, 427},
        {796, 461},
        {833, 486},
        {812, 553},
        {861, 660},
        {813, 682},
        {776, 657},
        {745, 683},
        {664, 655},
        {732, 550},
        {710, 482},
        {757, 453}},
       dark);
  poly({{719, 479},
        {688, 552},
        {670, 585},
        {714, 612},
        {761, 507},
        {837, 583},
        {854, 572},
        {829, 482},
        {789, 462}},
       dark);
  for (int i = 0; i < 11; i++) {
    double a = 738 + i * 6;
    line({a, 565}, {a + (i - 6) * 8, 662}, rnd(.8, 4), 0x452238, .53);
  }
  dot(777, 420, 28, 38, dark);
  poly({{681, 426}, {773, 375}, {865, 415}, {843, 425}, {713, 435}}, dark);
  for (int i = 0; i < 34; i++)
    line({773, 377}, {686 + 5. * i, 425 - i * .25}, .96, 0xe76134, .31);
  curve({680, 426}, {740, 433}, {828, 426}, {865, 415}, 6, dark);
  curve({614, 497}, {679, 505}, {818, 591}, {921, 603}, 8, dark);
  line({639, 489}, {649, 513}, 5, dark);
  for (int i = 0; i < 6; i++) {
    line({716. - i * 2, 490. + i * 8}, {740. - i * 2, 501. + i * 8}, 3,
         0x3e2231);
    line({802. + i * 2, 495. + i * 8}, {829. + i * 2, 485. + i * 8}, 3,
         0x492633);
  }
  line({704, 545}, {815, 567}, 8, 0x922239);
  curve({749, 460}, {778, 473}, {788, 461}, {800, 452}, 14, 0xac1829);
  line({799, 455}, {831, 482}, 3, 0xffac51, .9);
  line({831, 482}, {854, 565}, 2, 0xf68347, .8);
  line({809, 562}, {860, 660}, 2, 0xff9c4b, .8);
}
void save(string path) {
  auto image = CGBitmapContextCreateImage(c);
  auto url = CFURLCreateFromFileSystemRepresentation(
      nullptr, (const UInt8 *)path.data(), path.size(), false);
  auto dest =
      CGImageDestinationCreateWithURL(url, CFSTR("public.jpeg"), 1, nullptr);
  if (!image || !dest)
    exit(1);
  double quality = .947;
  auto q = CFNumberCreate(nullptr, kCFNumberDoubleType, &quality);
  auto opts = CFDictionaryCreateMutable(nullptr, 1, nullptr, nullptr);
  CFDictionarySetValue(opts, kCGImageDestinationLossyCompressionQuality, q);
  CGImageDestinationAddImage(dest, image, opts);
  if (!CGImageDestinationFinalize(dest))
    exit(1);
  CFRelease(opts);
  CFRelease(q);
  CFRelease(dest);
  CFRelease(url);
  CGImageRelease(image);
}
int main(int argc, char **argv) {
  if (argc != 4)
    return 1;
  char *tail = nullptr;
  long requested = strtol(argv[1], &tail, 10);
  if (!*argv[1] || *tail || requested < 0 || requested >= 4)
    return 2;
  scene = static_cast<int>(requested);
  S = strtod(argv[2], &tail);
  if (*tail || !isfinite(S) || S < 0.2 || S > 5)
    return 2;
  W = 1600 * S;
  H = 1000 * S;
  rng.seed(scene + 701);
  auto space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  c = CGBitmapContextCreate(nullptr, W, H, 8, 4 * W, space,
                            kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(space);
  if (!c)
    return 3;
  CGContextScaleCTM(c, S, -S);
  CGContextTranslateCTM(c, 0, -1000);
  CGContextSetLineCap(c, kCGLineCapRound);
  sky();
  ranges();
  switch (scene) {
  case 0:
    sakura();
    break;
  case 1:
    temple();
    break;
  case 2:
    kingdom();
    break;
  case 3:
    summit();
    break;
  }
  CGContextFlush(c);
  for (int i = 0; i < W * H; i++) {
    auto a = pixel(0, 0) + 4 * i;
    double x = double(i % W) / W - .5, y = double(i / W) / H - .5;
    put(a, get(a) + ((rnd() + rnd() - 1) * 10 - 47 * pow(x * x + y * y, 1.6)));
  }
  save(argv[3]);
  CGContextRelease(c);
}
