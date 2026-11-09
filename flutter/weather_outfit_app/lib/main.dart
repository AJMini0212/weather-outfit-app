import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/gestures.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:math';
import 'package:intl/intl.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';

/// 백엔드 주소. 로컬에서 `uvicorn main:app --reload` 로 띄운 서버를 가리킨다.
///
/// 다른 주소를 쓰려면 빌드 시 넘긴다(코드 수정 불필요):
///   flutter run --dart-define=API_BASE_URL=http://192.168.0.5:8000
///
/// 기본값은 플랫폼별로 갈린다 — 안드로이드 에뮬레이터는 자신의 localhost 가
/// 에뮬레이터 내부를 가리키므로, 호스트 PC 를 뜻하는 10.0.2.2 를 써야 한다.
const String _apiBaseUrlOverride = String.fromEnvironment('API_BASE_URL');

final String _baseUrl = _apiBaseUrlOverride.isNotEmpty
    ? _apiBaseUrlOverride
    : kIsWeb && !_isLocalHost(Uri.base.host)
        // 웹 앱은 백엔드가 함께 서빙하므로, 터널·LAN 주소로 접속했다면 그 주소를 그대로 쓴다
        ? Uri.base.origin
        : (!kIsWeb && defaultTargetPlatform == TargetPlatform.android
            ? 'http://10.0.2.2:8000'
            : 'http://127.0.0.1:8000');

bool _isLocalHost(String host) => host == 'localhost' || host == '127.0.0.1' || host == '::1';

// ============================================================
// 🎨 디자인 토큰 — `UI_UX 개선 요청/src/index.css` 의 :root 변수와 1:1 대응
// ============================================================
class AppColors {
  AppColors._();
  static const ink = Color(0xFF171714); // --ink : 본문·강조 배경
  static const muted = Color(0xFF77776F); // --muted : 보조 텍스트
  static const subtle = Color(0xFFA5A59E); // --subtle : 비활성 아이콘·플레이스홀더
  static const paper = Color(0xFFFFFFFF); // --paper : 카드·화면 배경
  static const onImageMuted = Color(0xFFDDDDD5); // --on-image-muted
  static const canvas = Color(0xFFF3F2ED); // --canvas
  static const surface = Color(0xFFF7F7F3); // --surface : 입력창·칩·지표 카드
  static const surfaceWarm = Color(0xFFF1EFE7); // --surface-warm : 노트·통계 카드
  static const line = Color(0xFFE7E6DF); // --line : 구분선·테두리
  static const accent = Color(0xFF7DD3FC); // --accent : 주요 버튼·배지
  static const accentStrong = Color(0xFF0284C7); // --accent-strong : 포인트·포커스
  static const success = Color(0xFF2C8549); // --success
  static const danger = Color(0xFFD64545);
  static const inkSoft = Color(0xFF35352F); // 어두운 카드 위 보조 버튼
  static const onInkMuted = Color(0xFFBDBDB4); // 어두운 카드 위 보조 텍스트
}

class AppRadius {
  AppRadius._();
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 18.0;
  static const xl = 26.0;
}

/// 시안의 --shadow-soft (0 8px 24px rgb(29 30 23 / 7%))
const List<BoxShadow> kSoftShadow = [
  BoxShadow(color: Color(0x121D1E17), blurRadius: 24, offset: Offset(0, 8)),
];

/// 시안의 토스트: 어두운 둥근 바 + 체크 아이콘. SnackBar 대신 이 함수를 쓰면
/// 이전 알림을 닫고 새 알림 하나만 보여준다.
void showAppToast(BuildContext context, String message,
    {IconData icon = Icons.check_rounded, SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, size: 17, color: AppColors.paper),
            const SizedBox(width: 9),
            Expanded(child: Text(message)),
          ],
        ),
        action: action,
        duration: const Duration(milliseconds: 2400),
      ),
    );
}

/// 화면 맨 위 7px 띠 (accent 36% · ink 6% · surface-warm 나머지)
class StatusAccentBar extends StatelessWidget {
  const StatusAccentBar({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 7,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 36, child: ColoredBox(color: AppColors.accent)),
          Expanded(flex: 6, child: ColoredBox(color: AppColors.ink)),
          Expanded(flex: 58, child: ColoredBox(color: AppColors.surfaceWarm)),
        ],
      ),
    );
  }
}

/// 탭 상단 제목: 작은 회색 eyebrow + 27px 굵은 제목
class PageHeader extends StatelessWidget {
  final String title;
  final String? eyebrow;
  final Widget? trailing;
  const PageHeader({super.key, required this.title, this.eyebrow, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eyebrow != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      eyebrow!,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: 0.9),
                    ),
                  ),
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 섹션 제목 (19px) + 보조 설명 + 우측 요소
class SectionHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const SectionHeading({super.key, required this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle != null && subtitle!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(subtitle!, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 작은 둥근 라벨 (기본: 반투명 ink 배경 + 흰 글씨)
class PillTag extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color background;
  final Color foreground;
  const PillTag(this.label, {super.key, this.icon, this.background = const Color(0xD1171714), this.foreground = AppColors.paper});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: foreground), const SizedBox(width: 4)],
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: foreground)),
        ],
      ),
    );
  }
}

/// 빈 상태: 64px 둥근 아이콘 상자 + 제목 + 설명 (+ 선택 위젯)
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? child;
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: AppColors.surfaceWarm, borderRadius: BorderRadius.circular(22)),
            child: Icon(icon, size: 30, color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, height: 1.7, color: AppColors.muted)),
          if (child != null) ...[const SizedBox(height: 22), child!],
        ],
      ),
    );
  }
}

/// 하단 5탭 내비게이션 — 활성 탭은 surface 배경 + 상단 accent-strong 막대
class AppBottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final int cartCount;
  const AppBottomNav({super.key, required this.currentIndex, required this.onTap, this.cartCount = 0});

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, '홈'),
    (Icons.wb_sunny_outlined, Icons.wb_sunny_rounded, '날씨'),
    (Icons.search_rounded, Icons.search_rounded, '검색'),
    (Icons.shopping_cart_outlined, Icons.shopping_cart_rounded, '장바구니'),
    (Icons.person_outline_rounded, Icons.person_rounded, '마이'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xF0FFFFFF),
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            height: 58,
            child: Row(
              children: [
                for (var i = 0; i < _items.length; i++)
                  Expanded(child: _buildItem(i)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(int i) {
    final (icon, activeIcon, label) = _items[i];
    final active = i == currentIndex;
    final color = active ? AppColors.ink : AppColors.subtle;
    return Semantics(
      selected: active,
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onTap(i),
        borderRadius: BorderRadius.circular(17),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: active ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(17),
          ),
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (active)
                Positioned(
                  top: 4,
                  child: Container(
                    width: 16,
                    height: 3,
                    decoration: BoxDecoration(color: AppColors.accentStrong, borderRadius: BorderRadius.circular(99)),
                  ),
                ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(active ? activeIcon : icon, size: 24, color: color),
                  const SizedBox(height: 3),
                  Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
                ],
              ),
              if (i == 3 && cartCount > 0)
                Positioned(
                  top: 4,
                  right: 13,
                  child: Container(
                    width: 17,
                    height: 17,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
                    child: Text(
                      cartCount > 9 ? '9+' : '$cartCount',
                      style: const TextStyle(fontSize: 9, color: AppColors.paper, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 시안의 search-form: surface 배경 입력창 + 지우기 버튼 + ink 소형 "검색" 버튼
class _SearchField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final VoidCallback onSubmit;
  final VoidCallback? onCleared;
  final bool large;
  const _SearchField({required this.controller, required this.hint, required this.onSubmit, this.onCleared, this.large = false});

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
    _focus.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasText = widget.controller.text.trim().isNotEmpty;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: widget.large ? 58 : 52,
      padding: const EdgeInsets.only(left: 15, right: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _focus.hasFocus ? AppColors.ink : AppColors.line),
        boxShadow: _focus.hasFocus ? const [BoxShadow(color: AppColors.surfaceWarm, spreadRadius: 3)] : null,
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: widget.large ? 22 : 20, color: AppColors.ink),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => widget.onSubmit(),
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: widget.hint,
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (hasText)
            Semantics(
              button: true,
              label: '검색어 지우기',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  widget.controller.clear();
                  widget.onCleared?.call();
                },
                child: Container(
                  width: 28,
                  height: 28,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: const BoxDecoration(color: AppColors.line, shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 16, color: AppColors.muted),
                ),
              ),
            ),
          SizedBox(
            height: 40,
            child: FilledButton(
              onPressed: hasText ? widget.onSubmit : null,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                disabledBackgroundColor: AppColors.ink.withValues(alpha: 0.38),
                disabledForegroundColor: AppColors.paper,
              ),
              child: const Text('검색', style: TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 브랜드 마크: 흰 둥근 사각형 안의 구름 + accent 해 배지 + ink 셔츠 배지 (시안의 splash-mark)
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 118});

  @override
  Widget build(BuildContext context) {
    final s = size / 118;
    return Transform.rotate(
      angle: -0.052,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: const Color(0xE6FFFFFF),
                borderRadius: BorderRadius.circular(35 * s),
                boxShadow: const [BoxShadow(color: Color(0x330284C7), blurRadius: 45, offset: Offset(0, 18))],
              ),
              child: Transform.translate(
                offset: Offset(-5 * s, 3 * s),
                child: Icon(Icons.cloud_outlined, size: 58 * s, color: AppColors.accentStrong),
              ),
            ),
            Positioned(
              top: 12 * s,
              right: 10 * s,
              child: Container(
                width: 43 * s,
                height: 43 * s,
                decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                child: Icon(Icons.wb_sunny_outlined, size: 27 * s, color: AppColors.ink),
              ),
            ),
            Positioned(
              right: -11 * s,
              bottom: -9 * s,
              child: Container(
                width: 47 * s,
                height: 47 * s,
                decoration: BoxDecoration(
                  color: AppColors.ink,
                  borderRadius: BorderRadius.circular(15 * s),
                  border: Border.all(color: const Color(0xFFA3DFFC), width: 4 * s),
                ),
                child: Icon(Icons.checkroom_rounded, size: 23 * s, color: AppColors.paper),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// accent 그라데이션 배경 (스플래시·로그인 상단)
const LinearGradient kAccentGradient = LinearGradient(
  begin: Alignment(-0.6, -1),
  end: Alignment(0.6, 1),
  colors: [Color(0xFFB4E5FD), AppColors.accent],
);

/// 장바구니 수량 조절 (− 수량 +). 1개일 때 − 는 비활성
class _QuantityStepper extends StatelessWidget {
  final String label;
  final int quantity;
  final ValueChanged<int> onChanged;
  const _QuantityStepper({required this.label, required this.quantity, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String semantic, VoidCallback? onTap) => Semantics(
          button: true,
          label: semantic,
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: Container(
              width: 29,
              height: 28,
              color: AppColors.surface,
              child: Icon(icon, size: 14, color: onTap == null ? AppColors.subtle : AppColors.ink),
            ),
          ),
        );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.remove_rounded, '$label 수량 줄이기', quantity > 1 ? () => onChanged(quantity - 1) : null),
          SizedBox(width: 28, child: Text('$quantity', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))),
          button(Icons.add_rounded, '$label 수량 늘리기', () => onChanged(quantity + 1)),
        ],
      ),
    );
  }
}

/// 상품 이미지 위 34px 흰 원형 찜 버튼
class _HeartButton extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  const _HeartButton({required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: selected ? '찜 해제' : '찜하기',
      child: Material(
        color: const Color(0xE6FFFFFF),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              selected ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              size: 19,
              color: selected ? AppColors.success : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// 상품 이미지 (프록시 경로) + 로딩·오류 자리표시
class ProductImage extends StatelessWidget {
  final String path;
  final double? height;
  final double? width;
  final int cacheSize;
  const ProductImage(this.path, {super.key, this.height, this.width, this.cacheSize = 360});

  @override
  Widget build(BuildContext context) {
    final url = path.startsWith('http') ? path : '$_baseUrl$path';
    return Image.network(
      url,
      height: height,
      width: width ?? double.infinity,
      fit: BoxFit.cover,
      cacheWidth: cacheSize,
      errorBuilder: (_, _, _) => Container(
        height: height,
        width: width,
        color: AppColors.surface,
        alignment: Alignment.center,
        child: const Icon(Icons.checkroom_outlined, color: AppColors.subtle),
      ),
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : Container(height: height, width: width, color: AppColors.surface),
    );
  }
}

// ============================================================
// 🛍️ 상품 & 장바구니 모델
// ============================================================

class Product {
  final String id;
  final String name;
  final String brand;
  final int price;
  final String imageUrl;
  final String category;
  final List<String> sizes;

  /// 원본(고화질) 이미지 URL. 이미지 검색 공급원일 때만 채워진다.
  final String fullImageUrl;

  /// 구매 가능 여부. 네이버 쇼핑 검색 API 종료 후 상품 이미지는
  /// 이미지 검색으로 가져오는데 가격·구매 링크가 없으므로 false 가 된다.
  /// false 면 가격과 장바구니 담기를 숨긴다.
  final bool purchasable;

  const Product({
    required this.id,
    required this.name,
    required this.brand,
    required this.price,
    required this.imageUrl,
    required this.category,
    required this.sizes,
    this.fullImageUrl = '',
    this.purchasable = true,
  });

  factory Product.fromJson(Map<String, dynamic> json, {String? fallbackCategory}) {
    final price = (json['price'] as num?)?.toInt() ?? 0;
    return Product(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      brand: json['brand']?.toString() ?? '',
      price: price,
      imageUrl: json['imageUrl']?.toString() ?? '',
      category: json['category']?.toString() ?? fallbackCategory ?? '전체',
      sizes: List<String>.from(json['sizes'] as List? ?? const ['F']),
      fullImageUrl: json['fullImageUrl']?.toString() ?? '',
      // 서버가 purchasable 을 안 내려주는 구버전이면 가격 유무로 판단
      purchasable: json['purchasable'] as bool? ?? price > 0,
    );
  }
}

/// 근처 의류 매장. 백엔드 `GET /stores/nearby` (네이버 지역 검색) 응답.
class Store {
  final String name;
  final String category;
  final String address;
  final String telephone;
  final String link;

  /// 현재 위치로부터의 거리(km). 좌표를 모르면 null.
  final double? distanceKm;

  const Store({
    required this.name,
    required this.category,
    required this.address,
    required this.telephone,
    required this.link,
    this.distanceKm,
  });

  factory Store.fromJson(Map<String, dynamic> json) => Store(
        name: json['name']?.toString() ?? '',
        category: json['category']?.toString() ?? '',
        address: json['address']?.toString() ?? '',
        telephone: json['telephone']?.toString() ?? '',
        link: json['link']?.toString() ?? '',
        distanceKm: (json['distanceKm'] as num?)?.toDouble(),
      );
}

class CartItem {
  final Product product;
  String size;
  int quantity;
  CartItem({required this.product, required this.size, this.quantity = 1});
}

// ============================================================
// 📦 주문 모델
// ============================================================
enum OrderStatus { ordered, preparing, shipping, delivered }

class OrderItem {
  final Product product;
  final String size;
  final int quantity;
  OrderItem({
    required this.product,
    required this.size,
    required this.quantity,
  });
}

class Order {
  final String id;
  final DateTime orderedAt;
  final List<OrderItem> items;
  final int totalPrice;
  final int shippingFee;
  OrderStatus status;
  final String trackingNumber;
  final String payMethod;
  final String deliveryMethod;

  Order({
    required this.id,
    required this.orderedAt,
    required this.items,
    required this.totalPrice,
    required this.shippingFee,
    this.status = OrderStatus.ordered,
    required this.trackingNumber,
    this.payMethod = '신용카드',
    this.deliveryMethod = '일반배송',
  });

  String get statusText {
    switch (status) {
      case OrderStatus.ordered:
        return '주문완료';
      case OrderStatus.preparing:
        return '상품준비중';
      case OrderStatus.shipping:
        return '배송중';
      case OrderStatus.delivered:
        return '배송완료';
    }
  }

  Color get statusColor {
    switch (status) {
      case OrderStatus.ordered:
        return AppColors.accentStrong;
      case OrderStatus.preparing:
        return const Color(0xFFB7791F);
      case OrderStatus.shipping:
        return AppColors.ink;
      case OrderStatus.delivered:
        return AppColors.success;
    }
  }

  String get representName {
    if (items.isEmpty) return '-';
    return items.length == 1
        ? items.first.product.name
        : '${items.first.product.name} 외 ${items.length - 1}건';
  }
}

class _TrackingStep {
  final String label;
  final String desc;
  final IconData icon;
  final DateTime date;
  final bool done;
  const _TrackingStep({
    required this.label,
    required this.desc,
    required this.icon,
    required this.date,
    required this.done,
  });
}

// 옷 조합 추천 관련 클래스
class OutfitItem {
  final int id;
  final String category;
  final String imageUrl;
  final String color;
  final String style;
  final String description;

  OutfitItem({
    required this.id,
    required this.category,
    required this.imageUrl,
    required this.color,
    required this.style,
    required this.description,
  });

  factory OutfitItem.fromJson(Map<String, dynamic> json) {
    return OutfitItem(
      id: json['id'] as int,
      category: json['category'] as String,
      imageUrl: json['image_url'] as String,
      color: json['color'] as String,
      style: json['style'] as String,
      description: json['description'] as String? ?? '',
    );
  }
}

class OutfitRecommendation {
  final String explanation;
  final List<OutfitItem> items;
  final String city;
  final Map<String, dynamic> weather;

  OutfitRecommendation({
    required this.explanation,
    required this.items,
    required this.city,
    required this.weather,
  });

  factory OutfitRecommendation.fromJson(Map<String, dynamic> json) {
    final outfitData = json['outfit'] as Map<String, dynamic>;
    final itemsData = outfitData['items'] as List<dynamic>;

    return OutfitRecommendation(
      explanation: outfitData['explanation'] as String,
      items: itemsData.map((item) => OutfitItem.fromJson(item as Map<String, dynamic>)).toList(),
      city: json['city'] as String,
      weather: json['weather'] as Map<String, dynamic>,
    );
  }
}

const List<String> _categories = ['전체', '상의', '하의', '아우터', '신발', '악세서리'];

final List<Product> _allProducts = [
  Product(
    id: '1',
    name: '오버핏 코튼 셔츠',
    brand: 'MUSINSA Standard',
    price: 39000,
    imageUrl: 'https://picsum.photos/seed/p1/400/500',
    category: '상의',
    sizes: ['S', 'M', 'L', 'XL'],
  ),
  Product(
    id: '2',
    name: '와이드 데님 팬츠',
    brand: "Levi's",
    price: 89000,
    imageUrl: 'https://picsum.photos/seed/p2/400/500',
    category: '하의',
    sizes: ['28', '30', '32', '34'],
  ),
  Product(
    id: '3',
    name: '크롭 후드 집업',
    brand: 'Nike',
    price: 69000,
    imageUrl: 'https://picsum.photos/seed/p3/400/500',
    category: '상의',
    sizes: ['XS', 'S', 'M', 'L'],
  ),
  Product(
    id: '4',
    name: '슬림 슬랙스',
    brand: 'SPAO',
    price: 49000,
    imageUrl: 'https://picsum.photos/seed/p4/400/500',
    category: '하의',
    sizes: ['S', 'M', 'L', 'XL'],
  ),
  Product(
    id: '5',
    name: '울 블렌드 코트',
    brand: 'ZARA',
    price: 159000,
    imageUrl: 'https://picsum.photos/seed/p5/400/500',
    category: '아우터',
    sizes: ['XS', 'S', 'M', 'L'],
  ),
  Product(
    id: '6',
    name: '캔버스 스니커즈',
    brand: 'Converse',
    price: 79000,
    imageUrl: 'https://picsum.photos/seed/p6/400/500',
    category: '신발',
    sizes: ['240', '245', '250', '255', '260', '265', '270'],
  ),
  Product(
    id: '7',
    name: '스트라이프 니트',
    brand: 'H&M',
    price: 35000,
    imageUrl: 'https://picsum.photos/seed/p7/400/500',
    category: '상의',
    sizes: ['S', 'M', 'L'],
  ),
  Product(
    id: '8',
    name: '카고 팬츠',
    brand: 'Carhartt',
    price: 119000,
    imageUrl: 'https://picsum.photos/seed/p8/400/500',
    category: '하의',
    sizes: ['28', '30', '32', '34', '36'],
  ),
  Product(
    id: '9',
    name: '데님 재킷',
    brand: 'Wrangler',
    price: 99000,
    imageUrl: 'https://picsum.photos/seed/p9/400/500',
    category: '아우터',
    sizes: ['S', 'M', 'L', 'XL'],
  ),
  Product(
    id: '10',
    name: '로퍼 슈즈',
    brand: 'ALDO',
    price: 89000,
    imageUrl: 'https://picsum.photos/seed/p10/400/500',
    category: '신발',
    sizes: ['240', '245', '250', '255', '260', '265'],
  ),
  Product(
    id: '11',
    name: '미니멀 크루넥 티',
    brand: 'COS',
    price: 45000,
    imageUrl: 'https://picsum.photos/seed/p11/400/500',
    category: '상의',
    sizes: ['XS', 'S', 'M', 'L', 'XL'],
  ),
  Product(
    id: '12',
    name: '플리스 집업',
    brand: 'Patagonia',
    price: 189000,
    imageUrl: 'https://picsum.photos/seed/p12/400/500',
    category: '아우터',
    sizes: ['S', 'M', 'L', 'XL'],
  ),
  Product(
    id: '13',
    name: '스키니 진',
    brand: 'Uniqlo',
    price: 59000,
    imageUrl: 'https://picsum.photos/seed/p13/400/500',
    category: '하의',
    sizes: ['26', '27', '28', '29', '30', '32'],
  ),
  Product(
    id: '14',
    name: '청키 스니커즈',
    brand: 'New Balance',
    price: 129000,
    imageUrl: 'https://picsum.photos/seed/p14/400/500',
    category: '신발',
    sizes: ['245', '250', '255', '260', '265', '270', '275'],
  ),
  Product(
    id: '15',
    name: '레더 벨트',
    brand: 'Tommy Hilfiger',
    price: 49000,
    imageUrl: 'https://picsum.photos/seed/p15/400/500',
    category: '악세서리',
    sizes: ['Free'],
  ),
  Product(
    id: '16',
    name: '버킷햇',
    brand: 'Kangol',
    price: 55000,
    imageUrl: 'https://picsum.photos/seed/p16/400/500',
    category: '악세서리',
    sizes: ['Free'],
  ),
  Product(
    id: '17',
    name: '린넨 셔츠',
    brand: 'Massimo Dutti',
    price: 89000,
    imageUrl: 'https://picsum.photos/seed/p17/400/500',
    category: '상의',
    sizes: ['S', 'M', 'L', 'XL'],
  ),
  Product(
    id: '18',
    name: '와이드 조거팬츠',
    brand: 'Adidas',
    price: 69000,
    imageUrl: 'https://picsum.photos/seed/p18/400/500',
    category: '하의',
    sizes: ['S', 'M', 'L', 'XL', 'XXL'],
  ),
];

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 웹은 번들 폰트를 첫 프레임 이후에 내려받아, 그 사이 한글이 □ 로 보인다.
  // 스플래시부터 바로 제대로 보이도록 첫 프레임 전에 미리 불러온다.
  if (kIsWeb) {
    try {
      await (FontLoader('NotoSansKR')
            ..addFont(rootBundle.load('assets/fonts/NotoSansKR-Regular.otf'))
            ..addFont(rootBundle.load('assets/fonts/NotoSansKR-Medium.otf'))
            ..addFont(rootBundle.load('assets/fonts/NotoSansKR-Bold.otf')))
          .load()
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      // 실패해도 앱은 그대로 띄운다 (엔진이 나중에 폰트를 적용한다)
    }
  }
  runApp(const WeatherStyleApp());
}

// 마우스/트랙패드 드래그로도 스크롤 가능하게 하는 ScrollBehavior
// (웹/데스크톱에서 가로 ListView를 마우스로 끌어 스크롤하려면 필요)
class _AppScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

/// 시안(index.css)의 타이포·버튼·입력창·칩 규칙을 Material 테마로 옮긴 것.
/// 화면 코드는 가능한 한 이 테마를 따르고, 예외만 AppColors 로 직접 지정한다.
ThemeData _buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: AppColors.ink,
    onPrimary: AppColors.paper,
    secondary: AppColors.accent,
    onSecondary: AppColors.ink,
    tertiary: AppColors.accentStrong,
    surface: AppColors.paper,
    onSurface: AppColors.ink,
    surfaceContainerHighest: AppColors.surface,
    outline: AppColors.line,
    outlineVariant: AppColors.line,
    error: AppColors.danger,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'NotoSansKR',
    scaffoldBackgroundColor: AppColors.paper,
    splashFactory: InkSparkle.splashFactory,
  );
  final roundedSm = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    textTheme: base.textTheme
        .apply(bodyColor: AppColors.ink, displayColor: AppColors.ink)
        .copyWith(
          headlineSmall: const TextStyle(fontSize: 27, fontWeight: FontWeight.w700, letterSpacing: -1.1, height: 1.25),
          titleLarge: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.5),
          titleMedium: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          bodyMedium: const TextStyle(fontSize: 13, height: 1.5),
          bodySmall: const TextStyle(fontSize: 11, color: AppColors.muted),
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.paper,
      foregroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: 'NotoSansKR', fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.ink, letterSpacing: -0.5),
      iconTheme: IconThemeData(color: AppColors.ink),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1, space: 1),
    iconTheme: const IconThemeData(color: AppColors.ink),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.ink,
        disabledBackgroundColor: AppColors.line,
        disabledForegroundColor: AppColors.subtle,
        elevation: 0,
        shape: roundedSm,
        textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 14, fontWeight: FontWeight.w700),
        minimumSize: const Size(0, 44),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.ink,
        foregroundColor: AppColors.paper,
        shape: roundedSm,
        textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 13, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink,
        backgroundColor: AppColors.paper,
        side: const BorderSide(color: AppColors.line),
        shape: roundedSm,
        textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 13, fontWeight: FontWeight.w700),
        minimumSize: const Size(0, 40),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.muted,
        textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 12, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      hintStyle: const TextStyle(color: AppColors.subtle, fontSize: 14),
      labelStyle: const TextStyle(color: AppColors.muted, fontSize: 14),
      floatingLabelStyle: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w600),
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.ink, width: 1.4)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: const BorderSide(color: AppColors.danger)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.ink,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 12, color: AppColors.muted),
      secondaryLabelStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 12, color: AppColors.paper, fontWeight: FontWeight.w700),
      checkmarkColor: AppColors.paper,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    cardTheme: CardThemeData(
      color: AppColors.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: const BorderSide(color: AppColors.line),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: const TextStyle(fontFamily: 'NotoSansKR', color: AppColors.paper, fontSize: 13, fontWeight: FontWeight.w600),
      actionTextColor: AppColors.accent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      insetPadding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
      elevation: 8,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.accentStrong),
    dropdownMenuTheme: const DropdownMenuThemeData(
      menuStyle: MenuStyle(backgroundColor: WidgetStatePropertyAll(AppColors.paper)),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: AppColors.ink,
      unselectedLabelColor: AppColors.subtle,
      indicatorColor: AppColors.accentStrong,
    ),
  );
}

class WeatherStyleApp extends StatelessWidget {
  const WeatherStyleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Weather Style',
      debugShowCheckedModeBanner: false,
      scrollBehavior: _AppScrollBehavior(),
      theme: _buildAppTheme(),
      home: const AuthWrapper(),
    );
  }
}

class MainScreen extends StatefulWidget {
  final String token;
  final String userName;
  final String userEmail;
  final String userAge;
  final String userStyle;
  final String userGender; // '남성' / '여성' / '' (선택 안 함)

  const MainScreen({
    super.key,
    this.token = '',
    this.userName = '',
    this.userEmail = '',
    this.userAge = '20대',
    this.userStyle = '캐주얼',
    this.userGender = '',
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;

  // 사용자 정보
  late String _token;
  late String _userName;
  late String _userEmail;
  late String _userAge;
  late String _userStyle;
  late String _userGender;

  bool get _isLoggedIn => _token.isNotEmpty;

  // ==========================================
  // ⭐️ [STATE] 실시간 데이터를 저장할 변수들
  // ==========================================
  bool _isLoading = true; // 로딩 상태
  String _errorMessage = ""; // 에러 메시지

  // 기본값 설정 (서버 연결 실패 시 보여줄 데이터)
  String _city = "내 위치";
  double? _latitude;
  double? _longitude;
  double _temperature = 0.0;
  String _weatherStatus = "날씨 정보 없음";
  String _aiRecommendation = "실시간 날씨 기반 AI 코멘트가 여기에 표시됩니다.";
  String _ootdImageUrl =
      "https://images.unsplash.com/photo-1550639525-c97d455acf70?auto=format&fit=crop&w=600&q=80"; // 기본 옷 사진

  // 옷 조합 추천 데이터
  OutfitRecommendation? _outfitRecommendation;
  bool _outfitLoading = false;

  // AI 날씨 기반 추천 코디
  List<Product> _recommendedOutfit = [];

  // AI 착장 미리보기 (Gemini 이미지 생성 — 버튼을 눌렀을 때만, 유료)
  String? _aiPreviewUrl;
  bool _aiPreviewLoading = false;
  String _outfitTheme = '';

  // 날씨 상세 데이터 (날씨 탭에서 사용)
  double _humidity = 0.0;
  double _windSpeed = 0.0;
  double? _feelsLike; // 체감온도
  int? _pressure; // hPa
  int? _visibilityM; // 미터
  Map<String, dynamic>? _airQuality; // {aqi: 1~5, pm2_5, pm10} — 조회 실패 시 null

  // 검색
  final _searchController = TextEditingController();
  final _cityController = TextEditingController();
  String _selectedCategory = '전체';
  final List<String> _recentSearches = [];
  final List<String> _recentCities = [];
  final List<String> _favoriteCities = [];

  // 장바구니
  final List<CartItem> _cartItems = [];

  // 찜하기 — 검색·추천 결과는 매번 바뀌므로 찜한 상품 객체를 함께 보관한다
  final Set<String> _wishlist = {};
  final Map<String, Product> _wishlistProducts = {};

  // 주문
  final List<Order> _orders = [];

  // 상품 검색
  List<Product> _searchResults = [];
  int _currentPage = 1;
  int _totalCount = 0;
  String _lastQuery = '';
  bool _isSearching = false;

  /// 서버가 오타를 교정했을 때의 원래 검색어 ("셧츠"). 교정이 없으면 빈 문자열.
  String _correctedFrom = '';

  // 근처 의류 매장 (네이버 지역 검색)
  List<Store> _nearbyStores = [];
  bool _isLoadingStores = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _token = widget.token;
    _userName = widget.userName;
    _userEmail = widget.userEmail;
    _userAge = widget.userAge;
    _userStyle = widget.userStyle;
    _userGender = widget.userGender;
    _loadCitiesFromPreferences();
    _initLocationAndFetch();
  }

  Future<void> _loadCitiesFromPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _recentCities.addAll(
        prefs.getStringList('recentCities') ?? [],
      );
      _favoriteCities.addAll(
        prefs.getStringList('favoriteCities') ?? [],
      );
    });
  }

  Future<void> _saveCityToPreferences(String city) async {
    if (!_recentCities.contains(city)) {
      setState(() {
        _recentCities.insert(0, city);
        if (_recentCities.length > 10) _recentCities.removeLast();
      });
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('recentCities', _recentCities);
  }

  Future<void> _toggleFavoriteCity(String city) async {
    setState(() {
      if (_favoriteCities.contains(city)) {
        _favoriteCities.remove(city);
      } else {
        _favoriteCities.add(city);
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('favoriteCities', _favoriteCities);
  }

  // ==========================================
  // 🛍️ [CART] 장바구니 기능
  // ==========================================
  void addToCart(Product product, String size, {bool showMessage = true}) {
    setState(() {
      final existing = _cartItems.indexWhere(
        (item) => item.product.id == product.id && item.size == size,
      );
      if (existing >= 0) {
        _cartItems[existing].quantity++;
      } else {
        _cartItems.add(CartItem(product: product, size: size));
      }
    });
    if (!showMessage) return;
    showAppToast(context, '장바구니에 담았어요');
  }

  // ==========================================
  // 💌 [WISHLIST] 찜하기 기능
  // ==========================================
  void toggleWishlist(Product product) {
    setState(() {
      if (_wishlist.contains(product.id)) {
        _wishlist.remove(product.id);
        _wishlistProducts.remove(product.id);
      } else {
        _wishlist.add(product.id);
        _wishlistProducts[product.id] = product;
      }
    });
  }

  // ==========================================
  // 👗 [OUTFIT] 날씨 기반 코디 추천
  // ==========================================
  void _buildOutfitFromWeather(double temperature, String weatherStatus) {
    final tops = _allProducts.where((p) => p.category == '상의').toList();
    final bottoms = _allProducts.where((p) => p.category == '하의').toList();
    final shoes = _allProducts.where((p) => p.category == '신발').toList();
    final outers = _allProducts.where((p) => p.category == '아우터').toList();
    final accessories = _allProducts
        .where((p) => p.category == '악세서리')
        .toList();

    tops.shuffle();
    bottoms.shuffle();
    shoes.shuffle();
    outers.shuffle();
    accessories.shuffle();

    final List<Product> outfit = [];

    if (temperature >= 25) {
      _outfitTheme = '🌞 더운 날씨 · 시원한 여름 룩';
      if (tops.isNotEmpty) outfit.add(tops.first);
      if (bottoms.isNotEmpty) outfit.add(bottoms.first);
      if (shoes.isNotEmpty) outfit.add(shoes.first);
      if (accessories.isNotEmpty) outfit.add(accessories.first);
    } else if (temperature >= 15) {
      _outfitTheme = '🍃 선선한 날씨 · 레이어드 캐주얼';
      if (tops.isNotEmpty) outfit.add(tops.first);
      if (bottoms.isNotEmpty) outfit.add(bottoms.first);
      if (outers.isNotEmpty) outfit.add(outers.first);
      if (shoes.isNotEmpty) outfit.add(shoes.first);
    } else if (temperature >= 5) {
      _outfitTheme = '🍂 쌀쌀한 날씨 · 따뜻한 레이어링';
      if (tops.isNotEmpty) outfit.add(tops.first);
      if (outers.isNotEmpty) outfit.add(outers.first);
      if (bottoms.isNotEmpty) outfit.add(bottoms.first);
      if (shoes.isNotEmpty) outfit.add(shoes.first);
      if (accessories.isNotEmpty) outfit.add(accessories.first);
    } else {
      _outfitTheme = '🧊 추운 날씨 · 두꺼운 방한 코디';
      if (tops.isNotEmpty) outfit.add(tops.first);
      if (outers.length >= 2) {
        outfit.add(outers[0]);
        outfit.add(outers[1]);
      } else if (outers.isNotEmpty) {
        outfit.add(outers.first);
      }
      if (bottoms.isNotEmpty) outfit.add(bottoms.first);
      if (shoes.isNotEmpty) outfit.add(shoes.first);
      if (accessories.isNotEmpty) outfit.add(accessories.first);
    }

    _recommendedOutfit = outfit;
  }

  void _addOutfitToCart() {
    // 가격·구매 링크가 없는 상품(image 공급원)은 담지 않는다 — 개별 담기 버튼과 같은 기준
    final purchasable = _recommendedOutfit.where((p) => p.purchasable).toList();
    final skipped = _recommendedOutfit.length - purchasable.length;
    for (final product in purchasable) {
      addToCart(
        product,
        product.sizes.isNotEmpty ? product.sizes.first : 'F',
        showMessage: false,
      );
    }
    final String message;
    if (purchasable.isEmpty) {
      message = '구매 가능한 상품이 없습니다. (가격 정보가 없는 상품)';
    } else if (skipped > 0) {
      message = '${purchasable.length}개 상품을 담았습니다. 가격 정보가 없는 $skipped개는 제외했어요.';
    } else {
      message = '${purchasable.length}개 상품이 장바구니에 추가되었습니다.';
    }
    showAppToast(context, message, icon: purchasable.isEmpty ? Icons.info_outline_rounded : Icons.check_rounded);
  }

  Future<void> _fetchOutfitProducts(double temperature, String weatherStatus) async {
    try {
      final Uri url = Uri.parse(
        '$_baseUrl/recommend-outfit-products?temperature=$temperature&weather_status=$weatherStatus&city=$_city',
      );

      print('[API] 호출: $url');

      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer $_token'},
      );

      print('[API] 상태 코드: ${response.statusCode}');
      print('[API] 응답: ${response.body}');

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        print('[API] 받은 상품 개수: ${data['items']?.length ?? 0}');

        setState(() {
          _recommendedOutfit = [];
          _aiPreviewUrl = null; // 코디가 바뀌면 이전 착장 이미지는 맞지 않는다
          for (var item in data['items'] ?? []) {
            _recommendedOutfit.add(
              Product.fromJson(item as Map<String, dynamic>),
            );
          }
          _outfitTheme = data['theme'] ?? _outfitTheme;
          print('[API] _recommendedOutfit 업데이트 완료 (${_recommendedOutfit.length}개)');
        });
      } else {
        print('[API] 실패: 상태 코드 ${response.statusCode}');
        print('[API] 폴백: 로컬 로직 사용');
        _buildOutfitFromWeather(temperature, weatherStatus);
      }
    } catch (e) {
      print('[날씨 기반 추천 에러] $e');
      print('[API] 폴백: 로컬 로직 사용');
      _buildOutfitFromWeather(temperature, weatherStatus);
    }
  }

  // ==========================================
  // 📦 [ORDER] 주문 생성
  // ==========================================
  void _placeOrder({
    required List<CartItem> items,
    required String payMethod,
    required String deliveryMethod,
  }) {
    // 1. 소계 + 배송비 계산
    final subtotal = items.fold<int>(
      0,
      (sum, item) => sum + item.product.price * item.quantity,
    );
    final shippingFee = subtotal >= 50000 ? 0 : 3000;
    final totalPrice = subtotal + shippingFee;

    // 2. 주문번호 생성 (WS20260527001 형식)
    final now = DateTime.now();
    final dateStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final orderId = 'WS$dateStr${(_orders.length + 1).toString().padLeft(3, '0')}';

    // 3. 운송장번호 생성
    final trackingNumber = (Random().nextInt(900000000) + 100000000).toString();

    // 4. OrderItem 리스트 생성
    final orderItems = items
        .map((item) => OrderItem(
              product: item.product,
              size: item.size,
              quantity: item.quantity,
            ))
        .toList();

    // 5. Order 객체 생성
    final order = Order(
      id: orderId,
      orderedAt: now,
      items: orderItems,
      totalPrice: totalPrice,
      shippingFee: shippingFee,
      status: OrderStatus.ordered,
      trackingNumber: trackingNumber,
      payMethod: payMethod,
      deliveryMethod: deliveryMethod,
    );

    // 6. 상태 업데이트
    setState(() {
      _orders.add(order);
      _cartItems.clear();
    });

    // 7. OrderDetailScreen으로 이동
    Navigator.of(context).popUntil((route) => route.isFirst);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OrderDetailScreen(order: order),
      ),
    );
  }

  Future<void> searchProducts(String query, int page) async {
    if (query.isEmpty) {
      setState(() => _searchResults = []);
      return;
    }

    setState(() => _isSearching = true);

    try {
      final url = Uri.parse(
        '$_baseUrl/search/products?query=$query&category=$_selectedCategory&page=$page'
      );
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));

        setState(() {
          if (page == 1) {
            _searchResults = [];
            _currentPage = 1;
          }

          for (var item in data['items']) {
            _searchResults.add(
              Product.fromJson(item as Map<String, dynamic>),
            );
          }

          _totalCount = data['totalCount'] as int? ?? 0;
          // 서버가 오타를 교정했으면 원래 검색어가 담겨 온다 ("셧츠" → "셔츠")
          _correctedFrom = data['correctedFrom']?.toString() ?? '';
          _lastQuery = (data['query']?.toString().isNotEmpty ?? false)
              ? data['query'].toString()
              : query;
          _currentPage = page;
        });
      }
    } catch (e) {
      setState(() => _errorMessage = '검색 실패: $e');
    } finally {
      setState(() => _isSearching = false);
    }
  }

  // ==========================================
  // 🏬 근처 의류 매장 조회 (네이버 지역 검색)
  // ==========================================
  Future<void> _fetchNearbyStores() async {
    if (_isLoadingStores) return;
    // 날씨 응답으로 지역명이 정해지기 전(초기값)에는 조회해도 결과가 없다.
    if (_city.isEmpty || _city == '내 위치') return;
    setState(() => _isLoadingStores = true);

    try {
      final params = <String, String>{'city': _city};
      if (_latitude != null && _longitude != null) {
        params['lat'] = _latitude.toString();
        params['lon'] = _longitude.toString();
      }
      final url = Uri.parse('$_baseUrl/stores/nearby')
          .replace(queryParameters: params);

      final response = await http.get(url);
      if (response.statusCode != 200) return;

      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final list = (data['stores'] as List? ?? const [])
          .map((s) => Store.fromJson(s as Map<String, dynamic>))
          .toList();

      if (!mounted) return;
      setState(() => _nearbyStores = list);
    } catch (_) {
      // 매장 목록은 부가 정보이므로 실패해도 화면을 막지 않는다
    } finally {
      if (mounted) setState(() => _isLoadingStores = false);
    }
  }

  // ==========================================
  // 📍 [GPS] 위치 권한 요청 및 좌표 가져오기
  // ==========================================
  Future<void> _initLocationAndFetch() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      // 위치 서비스 비활성화 → 기본 도시로 폴백
      fetchWeatherData();
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      // 권한 거부 → 기본 도시로 폴백
      fetchWeatherData();
      return;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 10),
        ),
      );
      setState(() {
        _latitude = position.latitude;
        _longitude = position.longitude;
      });
    } catch (_) {
      // GPS 오류 → 기본 도시로 폴백
    }

    fetchWeatherData();
  }

  // ==========================================
  // 🐍 [API 연동] 파이썬 서버와 통신하는 함수
  // ==========================================
  Future<void> _getNewRecommendation() async {
    // AI 스타일리스트 추천 새로고침
    setState(() {
      _isLoading = true;
      _errorMessage = "";
    });

    final Uri url;
    if (_latitude != null && _longitude != null) {
      url = Uri.parse(
        '$_baseUrl/recommend-smart?lat=$_latitude&lon=$_longitude',
      );
    } else {
      url = Uri.parse('$_baseUrl/recommend-smart?city=$_city');
    }

    try {
      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer $_token'},
      );

      if (response.statusCode == 200 && mounted) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        setState(() {
          _aiRecommendation = data['ai_recommendation'] ?? "추천을 불러올 수 없습니다.";
          _isLoading = false;
        });
      } else if (mounted) {
        setState(() {
          _errorMessage = "추천을 불러올 수 없습니다.";
          _isLoading = false;
        });
      }
    } catch (e) {
      print("추천 새로고침 오류: $e");
      if (mounted) {
        setState(() {
          _errorMessage = "서버와 연결할 수 없습니다.";
          _isLoading = false;
        });
      }
    }
  }

  Future<void> fetchWeatherData() async {
    setState(() {
      _isLoading = true; // 로딩 시작
      _errorMessage = ""; // 에러 초기화
    });

    // 💡 크롬 환경이면 127.0.0.1, 에뮬레이터면 10.0.2.2 (본인 환경에 맞게 확인!)
    // GPS 좌표가 있으면 lat/lon으로 요청, 없으면 기본 도시명으로 요청
    final Uri url;
    if (_latitude != null && _longitude != null) {
      url = Uri.parse(
        '$_baseUrl/recommend-smart?lat=$_latitude&lon=$_longitude',
      );
    } else {
      url = Uri.parse('$_baseUrl/recommend-smart?city=Seongnam');
    }

    try {
      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer $_token'},
      );

      if (response.statusCode == 200) {
        // 서버 응답 성공!
        final data = jsonDecode(utf8.decode(response.bodyBytes));

        setState(() {
          // 받아온 진짜 데이터로 변수 업데이트!
          _city = data['city'] ?? _city;
          _temperature = data['temperature'];
          _weatherStatus = data['weather_status'];
          _aiRecommendation = data['ai_recommendation'] ?? _aiRecommendation;

          // 상세 날씨 데이터 (날씨 탭용)
          _humidity = (data['humidity'] ?? 0).toDouble();
          _windSpeed = (data['wind_speed'] ?? 0).toDouble();
          _feelsLike = (data['feels_like'] as num?)?.toDouble();
          _pressure = (data['pressure'] as num?)?.toInt();
          _visibilityM = (data['visibility'] as num?)?.toInt();
          _airQuality = data['air_quality'] is Map
              ? Map<String, dynamic>.from(data['air_quality'])
              : null;

          // 추천 코디 사진 (첫 번째 옷 사용)
          if (data['recommended_clothes'] != null &&
              data['recommended_clothes'].isNotEmpty) {
            _ootdImageUrl = data['recommended_clothes'][0]['image_url'];
          }
          _isLoading = false; // 로딩 완료
        });

        // 날씨 기반 네이버 API 상품 추천 조회
        _fetchOutfitProducts(_temperature, _weatherStatus);
      } else {
        // 서버 응답 에러 (예: 500 에러)
        throw Exception('서버 응답 오류 (상태코드: ${response.statusCode})');
      }
    } catch (e) {
      // 네트워크 에러 등 발생 시
      print("🚨 API 연결 에러: $e");
      setState(() {
        _isLoading = false;
        _errorMessage = "서버와 연결할 수 없습니다. \n파이썬 서버가 켜져 있는지 확인해 주세요!";
      });
    }
  }

  Future<void> _fetchOutfitRecommendation() async {
    if (!_isLoggedIn || _outfitLoading) return;

    setState(() {
      _outfitLoading = true;
    });

    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/recommend-outfit?city=$_city'),
        headers: {'Authorization': 'Bearer $_token'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data['success'] == true) {
          setState(() {
            _outfitRecommendation = OutfitRecommendation.fromJson(data);
          });
          print('[옷 조합 추천] 로드 완료: ${data['outfit']['items'].length}개 항목');
        }
      } else {
        print('[옷 조합 추천] 오류: ${response.statusCode}');
      }
    } catch (e) {
      print('[옷 조합 추천] 요청 실패: $e');
    } finally {
      setState(() {
        _outfitLoading = false;
      });
    }
  }

  // ==========================================
  // 👤 [프로필] 수정 및 로그아웃
  // ==========================================
  void _showEditProfileDialog() {
    String selectedAge = _userAge;
    String selectedStyle = _userStyle;
    String selectedGender = _userGender;

    Widget group(String label, List<(String, String)> options, String value, ValueChanged<String> onSelect) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final (v, text) in options)
                  ChoiceChip(
                    label: Text(text),
                    selected: v == value,
                    showCheckmark: false,
                    onSelected: (_) => onSelect(v),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      color: v == value ? AppColors.paper : AppColors.muted,
                      fontWeight: v == value ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('스타일 프로필'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                group('성별 (AI 착장 이미지에 사용)', const [('남성', '남성'), ('여성', '여성'), ('', '선택 안 함')], selectedGender,
                    (v) => setDialogState(() => selectedGender = v)),
                group('연령대', [for (final a in const ['10대', '20대', '30대', '40대', '50대이상']) (a, a)], selectedAge,
                    (v) => setDialogState(() => selectedAge = v)),
                group('선호 스타일', [for (final a in const ['캐주얼', '스트릿', '포멀', '스포티', '미니멀']) (a, a)], selectedStyle,
                    (v) => setDialogState(() => selectedStyle = v)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(context);
                await _updateProfile(selectedAge, selectedStyle, selectedGender);
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _updateProfile(String age, String style, String gender) async {
    try {
      final response = await http.put(
        Uri.parse('$_baseUrl/auth/profile'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'age': age, 'style': style, 'gender': gender}),
      );
      if (response.statusCode == 200) {
        final genderChanged = gender != _userGender;
        setState(() {
          _userAge = age;
          _userStyle = style;
          _userGender = gender;
          if (genderChanged) _aiPreviewUrl = null; // 다른 성별로 다시 생성하도록
        });
        showAppToast(context, '스타일 프로필을 저장했어요');
        fetchWeatherData(); // 변경된 스타일로 AI 추천 갱신
      }
    } catch (e) {
      print('프로필 업데이트 오류: $e');
    }
  }

  void _showChangePasswordDialog() {
    final currentPwController = TextEditingController();
    final newPwController = TextEditingController();
    final confirmPwController = TextEditingController();
    String errorMsg = '';

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('비밀번호 변경'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentPwController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '현재 비밀번호',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: newPwController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '새 비밀번호',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmPwController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '새 비밀번호 확인',
                  border: OutlineInputBorder(),
                ),
              ),
              if (errorMsg.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  errorMsg,
                  style: const TextStyle(color: AppColors.danger, fontSize: 13),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.ink),
              onPressed: () async {
                if (newPwController.text != confirmPwController.text) {
                  setDialogState(() => errorMsg = '새 비밀번호가 일치하지 않습니다.');
                  return;
                }
                if (newPwController.text.length < 6) {
                  setDialogState(() => errorMsg = '비밀번호는 6자 이상이어야 합니다.');
                  return;
                }
                try {
                  final response = await http.put(
                    Uri.parse('$_baseUrl/auth/password'),
                    headers: {
                      'Authorization': 'Bearer $_token',
                      'Content-Type': 'application/json',
                    },
                    body: jsonEncode({
                      'current_password': currentPwController.text,
                      'new_password': newPwController.text,
                    }),
                  );
                  if (response.statusCode == 200) {
                    if (mounted) {
                      Navigator.pop(context);
                      showAppToast(context, '비밀번호가 변경되었습니다.');
                    }
                  } else {
                    final data = jsonDecode(utf8.decode(response.bodyBytes));
                    setDialogState(
                      () => errorMsg = data['detail'] ?? '변경에 실패했습니다.',
                    );
                  }
                } catch (_) {
                  setDialogState(() => errorMsg = '서버와 연결할 수 없습니다.');
                }
              },
              child: const Text('변경', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  void _showWithdrawDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('회원탈퇴'),
        content: const Text('탈퇴하면 모든 정보가 삭제되며\n복구할 수 없습니다. 탈퇴하시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              Navigator.pop(context);
              try {
                final response = await http.delete(
                  Uri.parse('$_baseUrl/auth/withdraw'),
                  headers: {'Authorization': 'Bearer $_token'},
                );
                if (response.statusCode == 200 && mounted) {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.remove('token');
                  setState(() {
                    _token = '';
                    _userName = '';
                    _userEmail = '';
                    _userAge = '20대';
                    _userStyle = '캐주얼';
                    _userGender = '';
                    _selectedIndex = 0;
                  });
                }
              } catch (_) {
                if (mounted) {
                  showAppToast(context, '서버와 연결할 수 없습니다.', icon: Icons.error_outline_rounded);
                }
              }
            },
            child: const Text('탈퇴', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    setState(() {
      _token = '';
      _userName = '';
      _userEmail = '';
      _userAge = '20대';
      _userStyle = '캐주얼';
      _userGender = '';
      _selectedIndex = 0;
    });
  }

  void _onItemTapped(int index) async {
    // 장바구니(3), 마이페이지(4)는 로그인 필요
    if ((index == 3 || index == 4) && !_isLoggedIn) {
      final result = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(
          builder: (_) => const LoginScreen(returnAfterLogin: true),
        ),
      );
      if (result != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('token', result['token']);
        setState(() {
          _token = result['token'];
          _userName = result['name'];
          _userEmail = result['email'];
          _userAge = result['age'];
          _userStyle = result['style'];
          _userGender = result['gender'] ?? '';
          _selectedIndex = index;
        });
        fetchWeatherData();
      }
      return;
    }
    setState(() => _selectedIndex = index);
    // 검색 탭(2) 진입 시 근처 매장을 한 번 불러온다 (이후는 캐시된 목록 사용)
    if (index == 2 && _nearbyStores.isEmpty) {
      _fetchNearbyStores();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 5개의 탭 화면 리스트
    final List<Widget> pages = [
      _buildHomeScreen(), // 0: 홈
      _buildWeatherScreen(), // 1: 날씨
      _buildSearchScreen(), // 2: 검색
      _buildCartScreen(), // 3: 장바구니
      _buildMyPageScreen(), // 4: 마이
    ];
    final cartCount = _cartItems.fold<int>(0, (sum, item) => sum + item.quantity);

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StatusAccentBar(),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOut,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.008), end: Offset.zero).animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(key: ValueKey(_selectedIndex), child: pages[_selectedIndex]),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomNav(
        currentIndex: _selectedIndex,
        onTap: _onItemTapped,
        cartCount: cartCount,
      ),
    );
  }

  // ==========================================
  // 🏠 [탭 0] 홈 화면 (OOTD)
  // ==========================================
  Widget _buildHomeScreen() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('오늘의 날씨와 코디를 준비하고 있어요', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
        ),
      );
    }

    if (_errorMessage.isNotEmpty) {
      return Center(
        child: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: '날씨를 불러오지 못했어요',
          message: _errorMessage,
          child: FilledButton.icon(
            onPressed: fetchWeatherData,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('다시 시도'),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: fetchWeatherData,
      child: ListView(
        padding: const EdgeInsets.only(top: 18, bottom: 28),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          _buildWeatherHero(),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 30, 22, 0),
            child: SectionHeading(
              title: '오늘의 추천 코디',
              subtitle: _outfitTheme.isNotEmpty ? _outfitTheme : '오늘 날씨에 맞춘 코디예요',
              trailing: _recommendedOutfit.isEmpty
                  ? null
                  : Text('${_recommendedOutfit.length}개 추천', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
            child: _buildLookPreview(),
          ),
          if (_recommendedOutfit.isNotEmpty) _buildOutfitCards(),
          _buildStylistNote(),
        ],
      ),
    );
  }

  /// 홈 상단 날씨 카드: ink 배경 + 우상단 accent 원 + 큰 기온
  Widget _buildWeatherHero() {
    final today = DateFormat('M월 d일').format(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 190),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.xl)),
        child: Stack(
          children: [
            Positioned(
              right: -75,
              top: -75,
              child: Container(
                width: 170,
                height: 170,
                decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: 0.92), shape: BoxShape.circle),
              ),
            ),
            Positioned(
              right: 14,
              top: 14,
              child: Semantics(
                label: '날씨 새로고침',
                button: true,
                child: InkWell(
                  onTap: fetchWeatherData,
                  customBorder: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(_weatherIcon(_weatherStatus), size: 44, color: AppColors.ink),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 23, 20, 23),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$today · $_city', style: const TextStyle(color: Color(0xFFC7C7BE), fontSize: 13)),
                  const SizedBox(height: 9),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        '${_temperature.round()}°',
                        style: const TextStyle(
                          color: AppColors.paper,
                          fontSize: 62,
                          fontWeight: FontWeight.w700,
                          height: 1,
                          letterSpacing: -4,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: PillTag(
                          _weatherStatus,
                          icon: _weatherIcon(_weatherStatus),
                          background: AppColors.accent,
                          foreground: AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _feelsLike != null
                        ? '체감 ${_feelsLike!.round()}° · 습도 ${_humidity.round()}%'
                        : '습도 ${_humidity.round()}% · 바람 ${_windSpeed.toStringAsFixed(1)}m/s',
                    style: const TextStyle(color: Color(0xFFD5D5CD), fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 날씨 상태 문자열 → 아이콘
  IconData _weatherIcon(String status) {
    if (status.contains('비') || status.contains('소나기')) return Icons.umbrella_outlined;
    if (status.contains('눈')) return Icons.ac_unit_rounded;
    if (status.contains('구름') || status.contains('흐림')) return Icons.cloud_outlined;
    if (status.contains('안개') || status.contains('박무')) return Icons.blur_on_rounded;
    if (status.contains('천둥') || status.contains('뇌우')) return Icons.thunderstorm_outlined;
    return Icons.wb_sunny_outlined;
  }

  /// 추천 코디 상품 이미지로 "입은 모습" 이미지를 생성한다 (/outfit-preview)
  Future<void> _generateAiPreview() async {
    if (_recommendedOutfit.isEmpty || _aiPreviewLoading) return;
    setState(() => _aiPreviewLoading = true);
    try {
      final response = await http
          .post(
            Uri.parse('$_baseUrl/outfit-preview'),
            headers: {
              'Content-Type': 'application/json',
              if (_isLoggedIn) 'Authorization': 'Bearer $_token',
            },
            body: jsonEncode({
              'image_urls': [
                for (final p in _recommendedOutfit) p.fullImageUrl.startsWith('http') ? p.fullImageUrl : p.imageUrl,
              ],
              'items': [for (final p in _recommendedOutfit) '${p.category} ${p.name}'],
              'temperature': _temperature,
              'weather_status': _weatherStatus,
              'style': _userStyle,
              'age': _userAge,
              'gender': _userGender,
            }),
          )
          .timeout(const Duration(seconds: 150));
      if (!mounted) return;
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 200) {
        setState(() => _aiPreviewUrl = '$_baseUrl${data['image_url']}');
      } else {
        showAppToast(context, data['detail'] ?? 'AI 이미지를 만들지 못했어요.', icon: Icons.error_outline_rounded);
      }
    } catch (_) {
      if (mounted) showAppToast(context, 'AI 이미지를 만들지 못했어요. 잠시 후 다시 시도해 주세요.', icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _aiPreviewLoading = false);
    }
  }

  /// "AI 착장 미리보기" — 추천 코디의 대표 이미지를 크게 보여준다
  Widget _buildLookPreview() {
    final heroPath = _recommendedOutfit.isNotEmpty
        ? _recommendedOutfit.first.imageUrl.replaceFirst('w=500', 'w=900')
        : _ootdImageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(19),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        // AI 이미지(세로 3:4)가 나오면 전신이 보이도록 칸을 세로로 늘린다
        height: _aiPreviewUrl != null ? 440 : 280,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _aiPreviewUrl != null
                ? Image.network(_aiPreviewUrl!, fit: BoxFit.cover, alignment: Alignment.topCenter)
                : ProductImage(heroPath, height: 280, cacheSize: 900),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment(0, -0.16),
                  colors: [Color(0xC710100E), Color(0x0010100E)],
                ),
              ),
            ),
            Positioned(
              left: 15,
              right: 15,
              bottom: 14,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('AI 착장 미리보기', style: TextStyle(color: AppColors.paper, fontSize: 14, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                          _aiPreviewUrl != null
                              ? '추천 코디를 바탕으로 AI가 그린 이미지예요'
                              : '${_temperature.round()}° $_weatherStatus에 맞춘 $_userStyle 코디',
                          style: const TextStyle(color: AppColors.onImageMuted, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  if (_aiPreviewUrl != null)
                    const PillTag('AI 생성', icon: Icons.auto_awesome_rounded, background: AppColors.accent, foreground: AppColors.ink)
                  else if (_recommendedOutfit.isNotEmpty)
                    FilledButton.icon(
                      onPressed: _aiPreviewLoading ? null : _generateAiPreview,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: AppColors.ink,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                      label: const Text('AI로 입어보기'),
                    )
                  else
                    const PillTag('추천', background: AppColors.accent, foreground: AppColors.ink),
                ],
              ),
            ),
            if (_aiPreviewLoading)
              Container(
                color: const Color(0xB3171714),
                alignment: Alignment.center,
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.accent)),
                    SizedBox(height: 14),
                    Text('AI가 추천 코디를 입혀 보는 중이에요', style: TextStyle(color: AppColors.paper, fontSize: 13, fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text('10~20초 정도 걸려요', style: TextStyle(color: AppColors.onImageMuted, fontSize: 11)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 👗 AI 코디 아이템 카드 + 합계·담기 바
  // ==========================================
  Widget _buildOutfitCards() {
    final formatter = NumberFormat('#,###');
    final total = _recommendedOutfit.fold<int>(0, (sum, p) => sum + p.price);
    final anyPurchasable = _recommendedOutfit.any((p) => p.purchasable);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 282,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: _recommendedOutfit.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => _buildOutfitCard(_recommendedOutfit[i], formatter),
          ),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(22, 6, 22, 0),
          padding: const EdgeInsets.only(top: 13, bottom: 18),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('코디 전체', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                    Text(
                      anyPurchasable ? '${formatter.format(total)}원' : '가격 정보 없음',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _fetchOutfitProducts(_temperature, _weatherStatus),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('다른 코디', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _addOutfitToCart,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 12, fontWeight: FontWeight.w700),
                ),
                icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                label: const Text('전체 담기'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOutfitCard(Product product, NumberFormat formatter) {
    final isWished = _wishlist.contains(product.id);
    return SizedBox(
      width: 160,
      child: Material(
        color: AppColors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(17),
          side: const BorderSide(color: AppColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showProductDetail(product),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 164,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ProductImage(product.imageUrl, height: 164, cacheSize: 320),
                    Positioned(top: 9, left: 9, child: PillTag(product.category)),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: _HeartButton(
                        selected: isWished,
                        onTap: () {
                          toggleWishlist(product);
                          setState(() {});
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 11, 11, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.brand.isEmpty ? '브랜드 미상' : product.brand,
                      style: const TextStyle(fontSize: 10, color: AppColors.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      product.name,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    product.purchasable
                        ? Text('${formatter.format(product.price)}원', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))
                        : const Text('가격 정보 없음', style: TextStyle(fontSize: 12, color: AppColors.subtle)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 스타일리스트 노트 (surface-warm 카드 + AI 마크)
  Widget _buildStylistNote() {
    return Container(
      margin: const EdgeInsets.fromLTRB(22, 20, 22, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.surfaceWarm, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 35,
            height: 35,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(11)),
            child: const Text('AI', style: TextStyle(color: AppColors.accent, fontSize: 11, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: Text('스타일리스트 노트', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                    Semantics(
                      label: '다른 추천 보기',
                      button: true,
                      child: InkWell(
                        onTap: _isLoading ? null : _getNewRecommendation,
                        borderRadius: BorderRadius.circular(8),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(Icons.refresh_rounded, size: 18, color: AppColors.muted),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  _aiRecommendation,
                  style: const TextStyle(fontSize: 12, height: 1.65, color: Color(0xFF56564F)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // ☀️ [탭 1] 날씨 상세 화면 - 진짜 데이터 연동
  // ==========================================
  Widget _buildWeatherScreen() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 30, 22, 28),
      children: [
        const PageHeader(eyebrow: '현재 위치 기준', title: '오늘의 날씨'),
        _buildCitySearchForm(),
        _buildCityShortcuts(),
        _buildWeatherMain(),
        _buildMetricGrid(),
        if (_airQuality != null) _buildAirCard(),
      ],
    );
  }

  void _selectCity(String city) {
    _saveCityToPreferences(city);
    setState(() => _city = city);
    fetchWeatherData();
    showAppToast(context, '$city 날씨로 업데이트했어요');
  }

  /// 도시 검색창 (surface 배경 + 검색 아이콘 + ink 소형 버튼)
  Widget _buildCitySearchForm() {
    void submit() {
      final city = _cityController.text.trim();
      if (city.isEmpty) return;
      _cityController.clear();
      FocusScope.of(context).unfocus();
      _selectCity(city);
    }

    return _SearchField(
      controller: _cityController,
      hint: '도시 또는 지역 검색 (예: Seoul)',
      onSubmit: submit,
    );
  }

  /// 즐겨찾기(★) + 최근 검색 도시 칩. 길게 누르면 즐겨찾기 토글
  Widget _buildCityShortcuts() {
    final cities = [
      ..._favoriteCities,
      ..._recentCities.where((c) => !_favoriteCities.contains(c)),
    ];
    if (cities.isEmpty) return const SizedBox(height: 4);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            const Text('최근 검색', style: TextStyle(fontSize: 11, color: AppColors.muted)),
            const SizedBox(width: 9),
            for (final city in cities.take(8))
              Padding(
                padding: const EdgeInsets.only(right: 7),
                child: Material(
                  color: AppColors.surface,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => _selectCity(city),
                    onLongPress: () {
                      final wasFavorite = _favoriteCities.contains(city);
                      _toggleFavoriteCity(city);
                      showAppToast(context, wasFavorite ? '$city 즐겨찾기를 해제했어요' : '$city 을(를) 즐겨찾기했어요',
                          icon: Icons.star_rounded);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_favoriteCities.contains(city)) ...[
                            const Icon(Icons.star_rounded, size: 13, color: AppColors.accentStrong),
                            const SizedBox(width: 3),
                          ],
                          Text(city, style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_recentCities.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => _recentCities.clear()),
                style: TextButton.styleFrom(minimumSize: const Size(0, 30), padding: const EdgeInsets.symmetric(horizontal: 6)),
                child: const Text('지우기', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
      ),
    );
  }

  /// 기온 요약 블록 (위치 · 큰 기온 · 상태 · 한 줄 조언)
  Widget _buildWeatherMain() {
    return Container(
      padding: const EdgeInsets.fromLTRB(2, 31, 2, 24),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.place_outlined, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(_city, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              Semantics(
                button: true,
                label: '날씨 새로고침',
                child: InkWell(
                  onTap: fetchWeatherData,
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Row(
                      children: [
                        Text('새로고침', style: TextStyle(fontSize: 10, color: AppColors.muted)),
                        SizedBox(width: 3),
                        Icon(Icons.refresh_rounded, size: 14, color: AppColors.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_temperature.round()}°',
                      style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w700, height: 1, letterSpacing: -5),
                    ),
                    if (_feelsLike != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('체감 ${_feelsLike!.round()}°', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ),
                  ],
                ),
              ),
              Icon(_weatherIcon(_weatherStatus), size: 86, color: AppColors.accentStrong),
            ],
          ),
          const SizedBox(height: 10),
          Text(_weatherStatus, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 7),
          Text(_weatherAdvice(), style: const TextStyle(fontSize: 12, height: 1.6, color: AppColors.muted)),
        ],
      ),
    );
  }

  /// 기온·강수·바람으로 만든 한 줄 옷차림 조언
  String _weatherAdvice() {
    final t = _feelsLike ?? _temperature;
    final rain = _weatherStatus.contains('비') || _weatherStatus.contains('소나기');
    final snow = _weatherStatus.contains('눈');
    final base = t >= 28
        ? '무더워요. 통기성 좋은 반팔과 얇은 하의를 추천해요.'
        : t >= 23
            ? '따뜻해요. 반팔이나 얇은 셔츠면 충분해요.'
            : t >= 17
                ? '선선해요. 얇은 겉옷을 하나 챙기세요.'
                : t >= 10
                    ? '쌀쌀해요. 니트나 재킷을 걸치세요.'
                    : t >= 4
                        ? '추워요. 코트와 따뜻한 이너를 입으세요.'
                        : '매우 추워요. 패딩과 목도리로 체온을 지키세요.';
    if (rain) return '$base 우산도 꼭 챙기세요.';
    if (snow) return '$base 미끄럽지 않은 신발을 신으세요.';
    if (_windSpeed >= 7) return '$base 바람이 강하니 바람막이가 좋아요.';
    return base;
  }

  /// 2×2 지표 카드 (습도 · 풍속 · 가시거리 · 기압)
  Widget _buildMetricGrid() {
    final metrics = <(IconData, String, String)>[
      (Icons.water_drop_outlined, '습도', '${_humidity.round()}%'),
      (Icons.air_rounded, '풍속', '${_windSpeed.toStringAsFixed(1)} m/s'),
      (Icons.visibility_outlined, '가시거리', _visibilityM == null ? '-' : '${(_visibilityM! / 1000).toStringAsFixed(_visibilityM! >= 10000 ? 0 : 1)} km'),
      (Icons.speed_rounded, '기압', _pressure == null ? '-' : '$_pressure hPa'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 23),
      child: GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 2.3,
        children: [
          for (final (icon, label, value) in metrics)
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(15)),
              child: Row(
                children: [
                  Icon(icon, size: 22),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                        const SizedBox(height: 2),
                        Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700), maxLines: 1),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 대기질 카드 (OpenWeatherMap AQI 1~5 등급)
  Widget _buildAirCard() {
    final aqi = (_airQuality!['aqi'] as num).toInt().clamp(1, 5);
    const grades = ['좋음', '양호', '보통', '나쁨', '매우 나쁨'];
    const messages = [
      '야외 활동하기 좋은 공기예요.',
      '대체로 깨끗한 공기예요.',
      '민감하다면 장시간 야외 활동은 줄이세요.',
      '외출 시 마스크를 챙기세요.',
      '가급적 실내에 머무르세요.',
    ];
    final pm25 = _airQuality!['pm2_5'] as num?;
    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('통합 대기질', style: TextStyle(fontSize: 11, color: AppColors.onInkMuted))),
              if (pm25 != null)
                Text('PM2.5 ', style: const TextStyle(fontSize: 11, color: AppColors.onInkMuted)),
              if (pm25 != null)
                Text(pm25.round().toString(), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.paper)),
              const SizedBox(width: 8),
              PillTag(grades[aqi - 1], background: aqi <= 2 ? AppColors.accent : const Color(0xFFF7C97E), foreground: AppColors.ink),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              for (var i = 1; i <= 5; i++) ...[
                Expanded(
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: i <= aqi ? AppColors.accent : const Color(0xFF44443E),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                if (i < 5) const SizedBox(width: 4),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(messages[aqi - 1], style: const TextStyle(fontSize: 11, color: AppColors.onInkMuted)),
        ],
      ),
    );
  }
  // ==========================================
  // 🔍 [탭 2] 상품 검색
  // ==========================================
  void _submitSearch([String? query]) {
    final q = (query ?? _searchController.text).trim();
    if (q.isEmpty) return;
    if (query != null) _searchController.text = q;
    FocusScope.of(context).unfocus();
    searchProducts(q, 1);
    setState(() {
      _recentSearches.remove(q);
      _recentSearches.insert(0, q);
      if (_recentSearches.length > 10) _recentSearches.removeLast();
    });
  }

  Widget _buildSearchScreen() {
    final displayProducts = _searchResults
        .where((p) => _selectedCategory == '전체' || p.category == _selectedCategory)
        .toList();
    final keywords = _recentSearches.isNotEmpty ? _recentSearches.take(6).toList() : const ['린넨 셔츠', '와이드 팬츠', '샌들'];

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 30, 22, 28),
      children: [
        const PageHeader(eyebrow: '원하는 스타일을 빠르게', title: '상품 검색'),
        _SearchField(
          controller: _searchController,
          hint: '상품명 또는 브랜드를 검색하세요',
          large: true,
          onSubmit: _submitSearch,
          onCleared: () => setState(() {
            _searchResults = [];
            _correctedFrom = '';
          }),
        ),
        // 서버(네이버 오타변환 API)가 검색어를 교정했을 때 안내
        if (_correctedFrom.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Icon(Icons.auto_fix_high_rounded, size: 15, color: AppColors.accentStrong),
                const SizedBox(width: 6),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      children: [
                        TextSpan(text: "'$_lastQuery'", style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                        const TextSpan(text: ' (으)로 검색했어요. '),
                        TextSpan(text: "'$_correctedFrom'", style: const TextStyle(decoration: TextDecoration.lineThrough)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        _buildCategoryChips(),
        if (_isSearching)
          const Padding(padding: EdgeInsets.symmetric(vertical: 80), child: Center(child: CircularProgressIndicator()))
        else if (_searchResults.isEmpty)
          EmptyState(
            icon: Icons.search_rounded,
            title: '무엇을 찾고 계세요?',
            message: '브랜드, 상품명으로 검색하거나\n카테고리에서 둘러보세요.',
            child: Column(
              children: [
                Text(_recentSearches.isNotEmpty ? '최근 검색어' : '인기 검색어',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.muted)),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final k in keywords)
                      OutlinedButton(
                        onPressed: () => _submitSearch(k),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 11),
                        ),
                        child: Text(k),
                      ),
                  ],
                ),
              ],
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(top: 25, bottom: 6),
            child: Row(
              children: [
                Text('검색 결과', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(width: 8),
                Text('${displayProducts.length}개',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success)),
              ],
            ),
          ),
          if (displayProducts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(child: Text('선택한 카테고리에 상품이 없어요', style: TextStyle(color: AppColors.muted))),
            ),
          for (final p in displayProducts) _buildProductCard(p),
          if (_currentPage * 20 < _totalCount)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: OutlinedButton(
                onPressed: () => searchProducts(_lastQuery, _currentPage + 1),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                child: const Text('결과 더보기'),
              ),
            ),
        ],
        _buildNearbyStoresSection(),
      ],
    );
  }

  Widget _buildCategoryChips() {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (_, i) {
          final cat = _categories[i];
          final selected = _selectedCategory == cat;
          return Semantics(
            selected: selected,
            button: true,
            child: Material(
              color: selected ? AppColors.ink : AppColors.surface,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => setState(() => _selectedCategory = cat),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 12,
                      color: selected ? AppColors.paper : AppColors.muted,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// 검색 결과 한 줄: 82px 썸네일 · 정보 · 원형 찜 버튼
  Widget _buildProductCard(Product product) {
    final formatter = NumberFormat('#,###');
    final isWishlisted = _wishlist.contains(product.id);
    return InkWell(
      onTap: () => _showProductDetail(product),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: ProductImage(product.imageUrl, width: 82, height: 82, cacheSize: 200),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [if (product.category != '전체') product.category, if (product.brand.isNotEmpty) product.brand].join(' · '),
                    style: const TextStyle(fontSize: 10, color: AppColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(product.name,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 7),
                  // 이미지 검색으로 가져온 코디는 가격이 없으므로 가격 대신 안내를 보여준다
                  product.purchasable
                      ? Text('${formatter.format(product.price)}원', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))
                      : const Row(
                          children: [
                            Icon(Icons.collections_outlined, size: 13, color: AppColors.subtle),
                            SizedBox(width: 4),
                            Text('코디 참고', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ],
                        ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: isWishlisted ? '찜 해제' : '찜하기',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  toggleWishlist(product);
                  setState(() {});
                },
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.line)),
                  child: Icon(
                    isWishlisted ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    size: 20,
                    color: isWishlisted ? AppColors.success : AppColors.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 근처 의류 매장 섹션 (네이버 지역 검색). 온라인 구매가 어려운 대신 오프라인 매장을 안내한다.
  Widget _buildNearbyStoresSection() {
    if (_isLoadingStores) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_nearbyStores.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(title: '$_city 근처 매장', subtitle: '가까운 순으로 보여드려요'),
          const SizedBox(height: 12),
          for (final store in _nearbyStores)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: AppColors.paper,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: AppColors.line),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(11)),
                    child: const Icon(Icons.storefront_outlined, size: 19),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(store.name,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(store.category,
                            style: const TextStyle(fontSize: 10, color: AppColors.muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 5),
                        Text(store.address, style: const TextStyle(fontSize: 11, color: AppColors.muted), maxLines: 2),
                        if (store.telephone.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(store.telephone, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                          ),
                      ],
                    ),
                  ),
                  if (store.distanceKm != null) ...[
                    const SizedBox(width: 10),
                    PillTag('${store.distanceKm!.toStringAsFixed(1)}km', background: AppColors.accent, foreground: AppColors.ink),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _showProductDetail(Product product) {
    String? selectedSize;
    final formatter = NumberFormat('#,###');
    final mainContext = context;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (_, setSheetState) => DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, controller) => Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(2)),
              ),
              Expanded(
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(19),
                      child: ProductImage(product.imageUrl.replaceFirst('w=500', 'w=900'), height: 300, cacheSize: 800),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        PillTag(product.category),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(product.brand.isEmpty ? '브랜드 미상' : product.brand,
                              style: const TextStyle(color: AppColors.muted, fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(product.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.5, height: 1.4)),
                    const SizedBox(height: 10),
                    if (product.purchasable)
                      Text('${formatter.format(product.price)}원', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700))
                    else
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: AppColors.surfaceWarm, borderRadius: BorderRadius.circular(AppRadius.md)),
                        child: const Row(
                          children: [
                            Icon(Icons.info_outline_rounded, size: 16, color: AppColors.muted),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text('코디 참고용 이미지예요. 가격·구매는 지원되지 않아요.',
                                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            ),
                          ],
                        ),
                      ),
                    // 가격이 없는 코디 참고 이미지는 사이즈 선택·담기를 제공하지 않는다
                    if (product.purchasable) ...[
                      const SizedBox(height: 24),
                      const Text('사이즈', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: product.sizes.map((size) {
                          final selected = selectedSize == size;
                          return ChoiceChip(
                            label: Text(size),
                            selected: selected,
                            showCheckmark: false,
                            onSelected: (_) => setSheetState(() => selectedSize = size),
                            labelStyle: TextStyle(
                              fontSize: 13,
                              color: selected ? AppColors.paper : AppColors.ink,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                            ),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        height: 57,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                            textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                          onPressed: selectedSize == null
                              ? null
                              : () {
                                  final existing = _cartItems.indexWhere(
                                    (c) => c.product.id == product.id && c.size == selectedSize,
                                  );
                                  setState(() {
                                    if (existing >= 0) {
                                      _cartItems[existing].quantity++;
                                    } else {
                                      _cartItems.add(CartItem(product: product, size: selectedSize!));
                                    }
                                  });
                                  Navigator.pop(sheetContext);
                                  showAppToast(
                                    mainContext,
                                    '장바구니에 담았어요',
                                    action: SnackBarAction(
                                      label: '보기',
                                      onPressed: () => setState(() => _selectedIndex = 3),
                                    ),
                                  );
                                },
                          child: Text(selectedSize == null ? '사이즈를 선택해 주세요' : '장바구니 담기'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  // ==========================================
  // 🛒 [탭 3] 장바구니
  // ==========================================
  void _openCheckout() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CartCheckoutScreen(
          cartItems: _cartItems,
          onPlaceOrder: ({required String payMethod, required String deliveryMethod}) {
            _placeOrder(items: _cartItems, payMethod: payMethod, deliveryMethod: deliveryMethod);
          },
        ),
      ),
    );
  }

  /// 항목 삭제 + "실행 취소" 토스트 (시안의 undo-bar)
  void _removeCartItem(CartItem item) {
    final index = _cartItems.indexOf(item);
    setState(() => _cartItems.remove(item));
    showAppToast(
      context,
      '상품을 삭제했어요',
      icon: Icons.delete_outline_rounded,
      action: SnackBarAction(
        label: '실행 취소',
        onPressed: () => setState(() => _cartItems.insert(index.clamp(0, _cartItems.length), item)),
      ),
    );
  }

  void _clearCart() {
    final backup = List<CartItem>.from(_cartItems);
    setState(() => _cartItems.clear());
    showAppToast(
      context,
      '장바구니를 비웠어요',
      icon: Icons.delete_outline_rounded,
      action: SnackBarAction(
        label: '실행 취소',
        onPressed: () => setState(() => _cartItems
          ..clear()
          ..addAll(backup)),
      ),
    );
  }

  Widget _buildCartScreen() {
    final formatter = NumberFormat('#,###');
    final subtotal = _cartItems.fold<int>(0, (sum, item) => sum + item.product.price * item.quantity);
    final shipping = (subtotal == 0 || subtotal >= 50000) ? 0 : 3000;
    final total = subtotal + shipping;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 28),
      children: [
        PageHeader(
          eyebrow: '${_cartItems.length}개의 상품',
          title: '장바구니',
          trailing: _cartItems.isEmpty
              ? null
              : TextButton(
                  onPressed: _clearCart,
                  child: const Text('전체 삭제', style: TextStyle(fontSize: 11, decoration: TextDecoration.underline)),
                ),
        ),
        if (_cartItems.isEmpty)
          EmptyState(
            icon: Icons.shopping_cart_outlined,
            title: '장바구니가 비었어요',
            message: '오늘의 날씨에 맞는 아이템을 담아보세요.',
            child: FilledButton.icon(
              onPressed: () => setState(() => _selectedIndex = 0),
              icon: const Icon(Icons.checkroom_outlined, size: 18),
              label: const Text('추천 코디 보러 가기'),
            ),
          )
        else
          for (final item in _cartItems)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: _cartItemCard(item, formatter)),
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.only(top: 19),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
          child: Column(
            children: [
              _priceRow('상품 금액', '${formatter.format(subtotal)}원'),
              _priceRow('배송비', shipping == 0 ? (subtotal == 0 ? '0원' : '무료') : '${formatter.format(shipping)}원'),
              Container(
                margin: const EdgeInsets.only(top: 11),
                padding: const EdgeInsets.fromLTRB(1, 18, 1, 14),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
                child: Row(
                  children: [
                    const Expanded(child: Text('총 결제금액', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                    Text('${formatter.format(total)}원', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              SizedBox(
                width: double.infinity,
                height: 57,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                    textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  onPressed: _cartItems.isEmpty ? null : _openCheckout,
                  child: Text(_cartItems.isEmpty ? '상품을 담아주세요' : '${formatter.format(total)}원 결제하기'),
                ),
              ),
              const SizedBox(height: 11),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_rounded, size: 14, color: AppColors.muted),
                  SizedBox(width: 5),
                  Text('안전한 결제를 위해 주문 전 옵션을 다시 확인해 주세요.', style: TextStyle(fontSize: 10, color: AppColors.muted)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cartItemCard(CartItem item, NumberFormat formatter) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.paper,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(17),
        boxShadow: kSoftShadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: ProductImage(item.product.imageUrl, width: 86, height: 100, cacheSize: 220),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 100,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.product.name,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.4),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 3),
                  Text(
                    [if (item.product.brand.isNotEmpty) item.product.brand, item.size].join(' · '),
                    style: const TextStyle(fontSize: 10, color: AppColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      _QuantityStepper(
                        label: item.product.name,
                        quantity: item.quantity,
                        onChanged: (q) => setState(() => item.quantity = q),
                      ),
                      const Spacer(),
                      Text('${formatter.format(item.product.price * item.quantity)}원',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Semantics(
            button: true,
            label: '${item.product.name} 삭제',
            child: InkWell(
              onTap: () => _removeCartItem(item),
              borderRadius: BorderRadius.circular(8),
              child: const Padding(
                padding: EdgeInsets.only(left: 6, bottom: 6),
                child: Icon(Icons.delete_outline_rounded, color: AppColors.muted, size: 18),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _priceRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 1),
      child: Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 12, color: AppColors.muted))),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
  // ==========================================
  // 👤 [탭 4] 마이
  // ==========================================
  Widget _buildMyPageScreen() {
    void notReady() => showAppToast(context, '아직 준비 중인 기능이에요', icon: Icons.schedule_rounded);

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 30, 22, 28),
      children: [
        const PageHeader(eyebrow: '나만의 스타일 공간', title: '마이'),
        _buildProfileCard(),
        _buildProfileFacts(),
        _myMenuGroup('쇼핑', [
          _myMenuTile(Icons.checkroom_outlined, '내 옷장',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ClosetScreen(token: _token)))),
          _myMenuTile(Icons.inventory_2_outlined, '주문 · 배송',
              value: _orders.isEmpty ? null : '${_orders.length}건',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderListScreen(orders: _orders)))),
          _myMenuTile(Icons.favorite_border_rounded, '찜한 상품', value: '${_wishlist.length}', onTap: () {
            final wishlistedProducts = _wishlistProducts.values.toList();
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => WishlistScreen(
                  wishlistedProducts: wishlistedProducts,
                  wishlist: _wishlist,
                  onToggleWishlist: toggleWishlist,
                  onAddToCart: addToCart,
                ),
              ),
            );
          }),
          _myMenuTile(Icons.place_outlined, '배송지 관리', onTap: notReady),
        ]),
        _myMenuGroup('설정', [
          _myMenuTile(Icons.notifications_none_rounded, '알림 설정', onTap: notReady),
          _myMenuTile(Icons.edit_outlined, '스타일 프로필', value: _userStyle, onTap: _showEditProfileDialog),
          _myMenuTile(Icons.lock_outline_rounded, '비밀번호 변경', onTap: _showChangePasswordDialog),
        ]),
        Container(
          margin: const EdgeInsets.only(top: 24),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _logout,
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  child: const Text('로그아웃', style: TextStyle(fontSize: 12, color: AppColors.ink)),
                ),
              ),
              Container(width: 1, height: 18, color: AppColors.line),
              Expanded(
                child: TextButton(
                  onPressed: _showWithdrawDialog,
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  child: const Text('회원탈퇴', style: TextStyle(fontSize: 12, color: AppColors.danger)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// ink 배경 프로필 카드 (accent 아바타 · 이름 · 이메일 · 활동 요약 · 편집 버튼)
  Widget _buildProfileCard() {
    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Container(
            width: 66,
            height: 66,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(22)),
            child: Text(
              _userName.isNotEmpty ? _userName.characters.first.toUpperCase() : '?',
              style: const TextStyle(color: AppColors.ink, fontSize: 23, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$_userName님',
                    style: const TextStyle(color: AppColors.paper, fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.5)),
                const SizedBox(height: 3),
                Text(_userEmail,
                    style: const TextStyle(color: AppColors.onInkMuted, fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 9),
                PillTag('주문 ${_orders.length}건 · 찜 ${_wishlist.length}개',
                    background: AppColors.inkSoft, foreground: AppColors.accent),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: '프로필 수정',
            child: Material(
              color: AppColors.inkSoft,
              borderRadius: BorderRadius.circular(11),
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: _showEditProfileDialog,
                child: const SizedBox(width: 34, height: 34, child: Icon(Icons.edit_outlined, size: 18, color: AppColors.paper)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// surface-warm 3칸 요약 (연령대 · 선호 스타일 · 회원 등급)
  Widget _buildProfileFacts() {
    final facts = [('연령대', _userAge), ('선호 스타일', _userStyle), ('회원 등급', '일반')];
    return Container(
      margin: const EdgeInsets.only(top: 12, bottom: 2),
      padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 8),
      decoration: BoxDecoration(color: AppColors.surfaceWarm, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          for (var i = 0; i < facts.length; i++)
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  border: i < facts.length - 1 ? const Border(right: BorderSide(color: AppColors.line)) : null,
                ),
                child: Column(
                  children: [
                    Text(facts[i].$1, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                    const SizedBox(height: 4),
                    Text(facts[i].$2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _myMenuGroup(String title, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.only(top: 25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(title,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: 0.4)),
          ),
          ...tiles,
        ],
      ),
    );
  }

  Widget _myMenuTile(IconData icon, String title, {String? value, VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 51),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, size: 20),
            ),
            const SizedBox(width: 11),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            if (value != null) ...[
              Text(value, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
              const SizedBox(width: 6),
            ],
            const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.subtle),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// 🔐 AuthWrapper — 저장된 토큰 확인 후 화면 분기
// ============================================================
class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  /// 스플래시를 최소한 이만큼은 보여준다 (토큰 확인이 빨라도 깜빡이지 않도록)
  static const _minSplash = Duration(milliseconds: 1400);

  @override
  void initState() {
    super.initState();
    _checkToken();
  }

  Future<void> _checkToken() async {
    final splashDone = Future.delayed(_minSplash);
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    Widget next = const MainScreen();

    if (token != null) {
      try {
        final response = await http
            .get(Uri.parse('$_baseUrl/auth/me'), headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final data = jsonDecode(utf8.decode(response.bodyBytes));
          next = MainScreen(
            token: token,
            userName: data['name'],
            userEmail: data['email'],
            userAge: data['age'],
            userStyle: data['style'],
            userGender: data['gender'] ?? '',
          );
        } else {
          await prefs.remove('token');
        }
      } catch (_) {
        await prefs.remove('token');
      }
    }

    await splashDone;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) => next,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => const SplashView(duration: _minSplash);
}

/// 시안의 스플래시: accent 그라데이션 + 반투명 원 + 브랜드 마크 + 진행 막대
class SplashView extends StatefulWidget {
  final Duration duration;
  const SplashView({super.key, required this.duration});

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.duration)..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final intro = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.45, curve: Cubic(0.2, 0.8, 0.2, 1)),
    );
    return Semantics(
      label: 'Weather Style 앱을 불러오는 중',
      liveRegion: true,
      child: Scaffold(
        body: Container(
          // Scaffold 는 body 에 느슨한 제약을 주므로 화면 전체를 채우도록 크기를 지정한다
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(gradient: kAccentGradient),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                top: -105,
                right: -120,
                child: Container(width: 270, height: 270, decoration: const BoxDecoration(color: Color(0x47FFFFFF), shape: BoxShape.circle)),
              ),
              Positioned(
                bottom: -190,
                left: -170,
                child: Container(width: 340, height: 340, decoration: const BoxDecoration(color: Color(0x47FFFFFF), shape: BoxShape.circle)),
              ),
              AnimatedBuilder(
                animation: intro,
                builder: (context, child) => Opacity(
                  opacity: reduceMotion ? 1 : intro.value,
                  child: Transform.translate(
                    offset: Offset(0, reduceMotion ? 0 : 14 * (1 - intro.value)),
                    child: Transform.scale(scale: reduceMotion ? 1 : 0.96 + 0.04 * intro.value, child: child),
                  ),
                ),
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BrandMark(),
                    SizedBox(height: 32),
                    Text('WEATHER STYLE', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: 3.2)),
                    SizedBox(height: 8),
                    Text('오늘의 날씨를, 오늘의 스타일로',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xB8171714), letterSpacing: 0.24)),
                  ],
                ),
              ),
              Positioned(
                bottom: 58,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    width: 88,
                    height: 3,
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (_, _) => LinearProgressIndicator(
                        value: Curves.easeInOut.transform(_controller.value),
                        backgroundColor: const Color(0x70FFFFFF),
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// 🔑 LoginScreen
// ============================================================
class LoginScreen extends StatefulWidget {
  final bool returnAfterLogin;
  const LoginScreen({super.key, this.returnAfterLogin = false});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  String _errorMessage = '';

  Future<void> _login() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': _emailController.text.trim(),
          'password': _passwordController.text,
        }),
      );

      final data = jsonDecode(utf8.decode(response.bodyBytes));

      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('token', data['token']);
        if (mounted) {
          if (widget.returnAfterLogin) {
            Navigator.of(context).pop(data);
          } else {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => MainScreen(
                  token: data['token'],
                  userName: data['name'],
                  userEmail: data['email'],
                  userAge: data['age'],
                  userStyle: data['style'],
                  userGender: data['gender'] ?? '',
                ),
              ),
            );
          }
        }
      } else {
        setState(() => _errorMessage = data['detail'] ?? '로그인에 실패했습니다.');
      }
    } catch (_) {
      setState(() => _errorMessage = '서버와 연결할 수 없습니다.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      body: SafeArea(
        child: Column(
          children: [
            const StatusAccentBar(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
                children: [
                  if (widget.returnAfterLogin)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: '뒤로',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    ),
                  // 브랜드 영역 (스플래시와 같은 마크·문구)
                  Container(
                    height: 260,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(gradient: kAccentGradient, borderRadius: BorderRadius.circular(AppRadius.xl)),
                    child: Stack(
                      children: [
                        Positioned(
                          top: -90,
                          right: -100,
                          child: Container(
                            width: 230,
                            height: 230,
                            decoration: const BoxDecoration(color: Color(0x47FFFFFF), shape: BoxShape.circle),
                          ),
                        ),
                        const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              BrandMark(size: 92),
                              SizedBox(height: 26),
                              Text('WEATHER STYLE', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 2.8)),
                              SizedBox(height: 6),
                              Text('오늘의 날씨를, 오늘의 스타일로',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xB8171714))),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text('로그인', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  const Text('로그인하면 내 옷장과 스타일에 맞춘 추천을 받을 수 있어요.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: '이메일', prefixIcon: Icon(Icons.mail_outline_rounded, size: 20)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passwordController,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(labelText: '비밀번호', prefixIcon: Icon(Icons.lock_outline_rounded, size: 20)),
                    onSubmitted: (_) => _login(),
                  ),
                  if (_errorMessage.isNotEmpty) _FormError(_errorMessage),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 57,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                        textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      onPressed: _isLoading ? null : _login,
                      child: _isLoading
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink))
                          : const Text('로그인'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => RegisterScreen(returnAfterLogin: widget.returnAfterLogin)),
                      ),
                      child: const Text.rich(
                        TextSpan(
                          text: '계정이 없으신가요? ',
                          children: [TextSpan(text: '회원가입', style: TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700))],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 폼 아래 오류 안내 (아이콘 + 빨간 문구)
class _FormError extends StatelessWidget {
  final String message;
  const _FormError(this.message);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        liveRegion: true,
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.danger),
            const SizedBox(width: 6),
            Expanded(child: Text(message, style: const TextStyle(color: AppColors.danger, fontSize: 12))),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// 📝 RegisterScreen
// ============================================================
class RegisterScreen extends StatefulWidget {
  final bool returnAfterLogin;
  const RegisterScreen({super.key, this.returnAfterLogin = false});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  String _selectedAge = '20대';
  String _selectedStyle = '캐주얼';
  String _selectedGender = ''; // '' = 선택 안 함
  bool _isLoading = false;
  String _errorMessage = '';

  Future<void> _register() async {
    if (_nameController.text.trim().isEmpty ||
        _emailController.text.trim().isEmpty ||
        _passwordController.text.isEmpty ||
        _confirmPasswordController.text.isEmpty) {
      setState(() => _errorMessage = '모든 항목을 입력해주세요.');
      return;
    }
    if (_passwordController.text != _confirmPasswordController.text) {
      setState(() => _errorMessage = '비밀번호가 일치하지 않습니다.');
      return;
    }
    if (_passwordController.text.length < 6) {
      setState(() => _errorMessage = '비밀번호는 6자 이상이어야 합니다.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': _nameController.text.trim(),
          'email': _emailController.text.trim(),
          'password': _passwordController.text,
          'age': _selectedAge,
          'style': _selectedStyle,
          'gender': _selectedGender,
        }),
      );

      final data = jsonDecode(utf8.decode(response.bodyBytes));

      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('token', data['token']);
        if (mounted) {
          if (widget.returnAfterLogin) {
            Navigator.of(context).pop(data);
          } else {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(
                builder: (_) => MainScreen(
                  token: data['token'],
                  userName: data['name'],
                  userEmail: data['email'],
                  userAge: data['age'],
                  userStyle: data['style'],
                  userGender: data['gender'] ?? '',
                ),
              ),
              (route) => false,
            );
          }
        }
      } else {
        setState(() => _errorMessage = data['detail'] ?? '회원가입에 실패했습니다.');
      }
    } catch (_) {
      setState(() => _errorMessage = '서버와 연결할 수 없습니다.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget choiceGroup(String label, List<String> options, String value, ValueChanged<String> onSelect) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final o in options)
                ChoiceChip(
                  label: Text(o),
                  selected: o == value,
                  showCheckmark: false,
                  onSelected: (_) => onSelect(o),
                  labelStyle: TextStyle(
                    fontSize: 12,
                    color: o == value ? AppColors.paper : AppColors.muted,
                    fontWeight: o == value ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
            ],
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('회원가입')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
          children: [
            const PageHeader(eyebrow: '1분이면 끝나요', title: '나만의 스타일 시작하기'),
            TextField(
              controller: _nameController,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '이름', prefixIcon: Icon(Icons.person_outline_rounded, size: 20)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '이메일', prefixIcon: Icon(Icons.mail_outline_rounded, size: 20)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '비밀번호',
                helperText: '6자 이상',
                prefixIcon: Icon(Icons.lock_outline_rounded, size: 20),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmPasswordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '비밀번호 확인', prefixIcon: Icon(Icons.lock_outline_rounded, size: 20)),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: AppColors.surfaceWarm, borderRadius: BorderRadius.circular(16)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('추천에 사용할 스타일 프로필', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 14),
                  choiceGroup('성별 (AI 착장 이미지에 사용)', const ['남성', '여성', '선택 안 함'],
                      _selectedGender.isEmpty ? '선택 안 함' : _selectedGender,
                      (v) => setState(() => _selectedGender = v == '선택 안 함' ? '' : v)),
                  const SizedBox(height: 16),
                  choiceGroup('연령대', const ['10대', '20대', '30대', '40대', '50대이상'], _selectedAge,
                      (v) => setState(() => _selectedAge = v)),
                  const SizedBox(height: 16),
                  choiceGroup('선호 스타일', const ['캐주얼', '스트릿', '포멀', '스포티', '미니멀'], _selectedStyle,
                      (v) => setState(() => _selectedStyle = v)),
                ],
              ),
            ),
            if (_errorMessage.isNotEmpty) _FormError(_errorMessage),
            const SizedBox(height: 24),
            SizedBox(
              height: 57,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                  textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 15, fontWeight: FontWeight.w800),
                ),
                onPressed: _isLoading ? null : _register,
                child: _isLoading
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink))
                    : const Text('가입하기'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// 👗 ClosetScreen — 내 옷장
// ============================================================
class ClosetScreen extends StatefulWidget {
  final String token;
  const ClosetScreen({super.key, required this.token});

  @override
  State<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends State<ClosetScreen> {
  List<dynamic> _items = [];
  bool _isLoading = true;
  bool _isUploading = false;
  String _filterCategory = '전체';

  static const _filterOptions = [
    '전체',
    '상의',
    '하의',
    '아우터',
    '신발',
    '악세서리',
    '원피스',
    '기타',
  ];

  @override
  void initState() {
    super.initState();
    _fetchCloset();
  }

  Future<void> _fetchCloset() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/closet'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      );
      if (response.statusCode == 200 && mounted) {
        setState(() {
          _items = jsonDecode(utf8.decode(response.bodyBytes));
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickAndUpload() async {
    // 카메라 / 갤러리 선택
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('카메라로 촬영'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('갤러리에서 선택'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null) return;

    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: source,
      imageQuality: 100,
    );
    if (pickedFile == null) return;

    setState(() => _isUploading = true);

    try {
      // 1단계: 파일 읽기
      print('[옷장] 파일 읽는 중: ${pickedFile.name}');
      final bytes = await pickedFile.readAsBytes();
      print('[옷장] 파일 크기: ${bytes.length} bytes');

      // 2단계: 요청 구성
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$_baseUrl/closet/upload'),
      );
      request.headers['Authorization'] = 'Bearer ${widget.token}';
      final filename = pickedFile.name.isNotEmpty
          ? pickedFile.name
          : 'image.jpg';

      // MIME 타입 자동 감지
      String mimeType = 'image/jpeg'; // 기본값
      if (filename.endsWith('.png')) {
        mimeType = 'image/png';
      } else if (filename.endsWith('.webp')) {
        mimeType = 'image/webp';
      } else if (filename.endsWith('.heic')) {
        mimeType = 'image/heic';
      }

      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename,
          contentType: http.MediaType('image', mimeType.split('/')[1]),
        ),
      );

      // 3단계: 전송
      print('[옷장] 서버로 전송 중...');
      final streamed = await request.send();
      final response = await http.Response.fromStream(streamed);
      print('[옷장] 서버 응답: ${response.statusCode}');

      if (response.statusCode == 200 && mounted) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final items = List<dynamic>.from(data['items'] ?? []);
        setState(() {
          for (var item in items.reversed) {
            _items.insert(0, item);
          }
        });
        showAppToast(context, data['message'] ?? '옷장에 추가됐어요!');
      } else if (mounted) {
        print('[옷장] 실패 응답: ${response.body}');
        showAppToast(context, '업로드 실패 (${response.statusCode})', icon: Icons.error_outline_rounded);
      }
    } catch (e, stack) {
      print('[옷장] 오류 발생: $e');
      print('[옷장] 스택: $stack');
      if (mounted) {
        showAppToast(context, '오류: $e', icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _deleteItem(Map item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('삭제'),
        content: Text('\'${item['description']}\' 을(를) 옷장에서 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.ink),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final response = await http.delete(
        Uri.parse('$_baseUrl/closet/${item['id']}'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      );
      if (response.statusCode == 200 && mounted) {
        setState(() => _items.removeWhere((i) => i['id'] == item['id']));
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filterCategory == '전체'
        ? _items
        : _items.where((i) => i['category'] == _filterCategory).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('내 옷장')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isUploading ? null : _pickAndUpload,
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.ink,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        icon: _isUploading
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink))
            : const Icon(Icons.add_a_photo_outlined, size: 20),
        label: Text(_isUploading ? '분석 중…' : '옷 추가', style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 96),
              children: [
                PageHeader(eyebrow: 'AI가 분석한 내 옷', title: '옷 ${_items.length}벌'),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _filterOptions.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 7),
                    itemBuilder: (_, i) {
                      final cat = _filterOptions[i];
                      final selected = _filterCategory == cat;
                      return ChoiceChip(
                        label: Text(cat),
                        selected: selected,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _filterCategory = cat),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          color: selected ? AppColors.paper : AppColors.muted,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                if (filtered.isEmpty)
                  EmptyState(
                    icon: Icons.checkroom_outlined,
                    title: _filterCategory == '전체' ? '옷장이 비어 있어요' : '$_filterCategory 옷이 없어요',
                    message: _filterCategory == '전체'
                        ? '옷 사진을 올리면 AI가 종류·색상·계절을\n분석해 추천에 활용해요.'
                        : '다른 카테고리를 선택해 보세요.',
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      childAspectRatio: 0.66,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 14,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) => _buildClosetTile(filtered[i]),
                  ),
              ],
            ),
    );
  }

  Widget _buildClosetTile(Map<String, dynamic> item) {
    final url = item['image_url'].startsWith('http')
        ? item['image_url']
        : '$_baseUrl${item['image_url']}?token=${widget.token}';
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ClothDetailScreen(item: item, token: widget.token)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: ColoredBox(
                    color: AppColors.surface,
                    child: Image.network(
                      url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.checkroom_outlined, color: AppColors.subtle, size: 32),
                    ),
                  ),
                ),
                if (item['season'] != null)
                  Positioned(top: 7, left: 7, child: PillTag(item['season'])),
                Positioned(
                  top: 5,
                  right: 5,
                  child: Semantics(
                    button: true,
                    label: '${item['description'] ?? '옷'} 삭제',
                    child: Material(
                      color: const Color(0xE6FFFFFF),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _deleteItem(item),
                        child: const SizedBox(width: 28, height: 28, child: Icon(Icons.close_rounded, size: 15)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(item['description'] ?? '기타',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.3),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Text(
            [item['color'], item['style']].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
            style: const TextStyle(fontSize: 10, color: AppColors.muted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// ============================================================
// 👗 ClothDetailScreen — 옷 상세보기
// ============================================================
class ClothDetailScreen extends StatelessWidget {
  final Map<String, dynamic> item;
  final String token;

  const ClothDetailScreen({
    super.key,
    required this.item,
    required this.token,
  });

  @override
  Widget build(BuildContext context) {
    final url = item['image_url'].startsWith('http') ? item['image_url'] : '$_baseUrl${item['image_url']}?token=$token';
    return Scaffold(
      appBar: AppBar(title: const Text('옷 상세')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(19),
            child: Container(
              height: 380,
              color: AppColors.surface,
              child: Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.checkroom_outlined, size: 64, color: AppColors.subtle),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              PillTag(item['category'] ?? '기타'),
              const SizedBox(width: 6),
              PillTag(item['season'] ?? '사계절', background: AppColors.accent, foreground: AppColors.ink),
            ],
          ),
          const SizedBox(height: 10),
          Text(item['description'] ?? '기타', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 8),
            decoration: BoxDecoration(color: AppColors.surfaceWarm, borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                _infoCell('카테고리', item['category'] ?? '기타', divider: true),
                _infoCell('색상', item['color'] ?? '알 수 없음', divider: true),
                _infoCell('스타일', item['style'] ?? '캐주얼'),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _deleteItem(context),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), foregroundColor: AppColors.danger),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('삭제'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ClothEditScreen(item: item, token: token)),
                  ),
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('정보 편집'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoCell(String label, String value, {bool divider = false}) {
    return Expanded(
      child: Container(
        decoration: BoxDecoration(border: divider ? const Border(right: BorderSide(color: AppColors.line)) : null),
        child: Column(
          children: [
            Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
  Future<void> _deleteItem(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("삭제 확인"),
        content: Text("'${item['description']}'을(를) 삭제할까요?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("취소"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("삭제"),
          ),
        ],
      ),
    );

    if (confirm == true && context.mounted) {
      try {
        final response = await http.delete(
          Uri.parse('$_baseUrl/closet/${item['id']}'),
          headers: {'Authorization': 'Bearer $token'},
        );

        if (response.statusCode == 200 && context.mounted) {
          showAppToast(context, "옷이 삭제되었습니다.");
          Navigator.pop(context, true);
        }
      } catch (e) {
        if (context.mounted) {
          showAppToast(context, "삭제 실패: $e", icon: Icons.error_outline_rounded);
        }
      }
    }
  }
}

// ============================================================
// ✏️ ClothEditScreen — 옷 편집
// ============================================================
class ClothEditScreen extends StatefulWidget {
  final Map<String, dynamic> item;
  final String token;

  const ClothEditScreen({
    super.key,
    required this.item,
    required this.token,
  });

  @override
  State<ClothEditScreen> createState() => _ClothEditScreenState();
}

class _ClothEditScreenState extends State<ClothEditScreen> {
  late String _category;
  late String _color;
  late String _style;
  late String _season;
  late String _description;
  late TextEditingController _descriptionController;

  final _categories = ['상의', '하의', '아우터', '신발', '악세서리', '원피스', '기타'];
  final _colors = ['화이트', '검은색', '베이지', '회색', '네이비', '카키', '빨강', '파랑'];
  final _styles = ['캐주얼', '스트릿', '포멀', '스포티', '미니멀'];
  final _seasons = ['봄', '여름', '가을', '겨울', '사계절'];

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _category = widget.item['category'] ?? '기타';
    _color = widget.item['color'] ?? '알 수 없음';
    _style = widget.item['style'] ?? '캐주얼';
    _season = widget.item['season'] ?? '사계절';
    _description = widget.item['description'] ?? '';
    _descriptionController = TextEditingController(text: _description);
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('옷 정보 편집')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
        children: [
          const PageHeader(eyebrow: 'AI 분석 결과를 다듬어요', title: '옷 정보'),
          TextField(
            controller: _descriptionController,
            onChanged: (value) => _description = value,
            decoration: const InputDecoration(labelText: '이름', hintText: '예: 오버핏 셔츠'),
            maxLines: 1,
          ),
          const SizedBox(height: 22),
          _buildDropdown('카테고리', _category, _categories, (v) => setState(() => _category = v)),
          _buildDropdown('색상', _color, _colors, (v) => setState(() => _color = v)),
          _buildDropdown('스타일', _style, _styles, (v) => setState(() => _style = v)),
          _buildDropdown('계절', _season, _seasons, (v) => setState(() => _season = v)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: const Text('취소'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _saveChanges,
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: _isLoading
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink))
                      : const Text('저장'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 선택지를 칩으로 보여준다 (드롭다운보다 한눈에 비교·선택 가능)
  Widget _buildDropdown(String label, String value, List<String> items, Function(String) onChanged) {
    final options = items.contains(value) ? items : [value, ...items];
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final o in options)
                ChoiceChip(
                  label: Text(o),
                  selected: o == value,
                  showCheckmark: false,
                  onSelected: (_) => onChanged(o),
                  labelStyle: TextStyle(
                    fontSize: 12,
                    color: o == value ? AppColors.paper : AppColors.muted,
                    fontWeight: o == value ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
  Future<void> _saveChanges() async {
    setState(() => _isLoading = true);

    try {
      final response = await http.put(
        Uri.parse('$_baseUrl/closet/${widget.item['id']}'),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'category': _category,
          'color': _color,
          'style': _style,
          'season': _season,
          'description': _description,
        }),
      );

      if (response.statusCode == 200 && mounted) {
        showAppToast(context, "변경사항이 저장되었습니다.");
        Navigator.pop(context, true);
      } else if (mounted) {
        showAppToast(context, "저장 실패 (${response.statusCode})", icon: Icons.error_outline_rounded);
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, "오류: $e", icon: Icons.error_outline_rounded);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}

// ============================================================
// 💌 WishlistScreen - 찜한 상품 화면
// ============================================================

class WishlistScreen extends StatefulWidget {
  final List<Product> wishlistedProducts;
  final Set<String> wishlist;
  final void Function(Product) onToggleWishlist;
  final void Function(Product, String, {bool showMessage}) onAddToCart;

  const WishlistScreen({
    super.key,
    required this.wishlistedProducts,
    required this.wishlist,
    required this.onToggleWishlist,
    required this.onAddToCart,
  });

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen> {
  final Set<String> _selected = {};
  final Map<String, String?> _selectedSizes = {};
  late List<Product> _products;

  @override
  void initState() {
    super.initState();
    _products = List.from(widget.wishlistedProducts);
    // 가격이 있는(구매 가능한) 상품만 장바구니 담기 대상으로 미리 선택한다
    for (final p in _products) {
      if (p.purchasable) _selected.add(p.id);
      _selectedSizes[p.id] = null;
    }
  }

  List<Product> get _purchasable => _products.where((p) => p.purchasable).toList();

  bool get _allSelected => _purchasable.isNotEmpty && _selected.length == _purchasable.length;

  void _toggleSelect(Product p) {
    if (!p.purchasable) return;
    setState(() => _selected.contains(p.id) ? _selected.remove(p.id) : _selected.add(p.id));
  }

  void _toggleSelectAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected.addAll(_purchasable.map((p) => p.id));
      }
    });
  }

  void _removeFromWishlist(Product product) {
    widget.onToggleWishlist(product);
    setState(() {
      _products.removeWhere((p) => p.id == product.id);
      _selected.remove(product.id);
      _selectedSizes.remove(product.id);
    });
    showAppToast(context, '찜 목록에서 제외했어요', icon: Icons.favorite_border_rounded);
  }

  List<Product> get _selectedWithoutSize =>
      _products.where((p) => _selected.contains(p.id) && _selectedSizes[p.id] == null).toList();

  List<Product> get _selectedProducts => _products.where((p) => _selected.contains(p.id)).toList();

  int get _selectedSubtotal => _selectedProducts.fold(0, (sum, p) => sum + p.price);

  Future<void> _showSizePicker(Product product) async {
    String? picked = _selectedSizes[product.id];
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSS) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(product.name,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              const Text('사이즈를 선택해 주세요', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: product.sizes.map((size) {
                  final sel = picked == size;
                  return ChoiceChip(
                    label: Text(size),
                    selected: sel,
                    showCheckmark: false,
                    onSelected: (_) => setSS(() => picked = size),
                    labelStyle: TextStyle(
                      fontSize: 13,
                      color: sel ? AppColors.paper : AppColors.ink,
                      fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.sm)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: picked == null
                      ? null
                      : () {
                          setState(() => _selectedSizes[product.id] = picked);
                          Navigator.pop(ctx);
                        },
                  child: Text(picked == null ? '사이즈를 선택해 주세요' : '확인'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _addSelectedToCart() {
    if (_selectedWithoutSize.isNotEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('사이즈를 선택해 주세요'),
          content: Text('${_selectedWithoutSize.map((p) => p.name).join(', ')}의 사이즈가 아직 선택되지 않았어요.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('확인'))],
        ),
      );
      return;
    }

    int addedCount = 0;
    for (final product in _selectedProducts) {
      final size = _selectedSizes[product.id];
      if (size != null) {
        widget.onAddToCart(product, size, showMessage: false);
        addedCount++;
      }
    }
    if (addedCount > 0) showAppToast(context, '$addedCount개 상품을 장바구니에 담았어요');
  }

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat('#,###');

    return Scaffold(
      appBar: AppBar(title: const Text('찜한 상품')),
      body: _products.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.favorite_border_rounded,
                title: '찜한 상품이 없어요',
                message: '마음에 드는 코디의 하트를 눌러\n이곳에 모아 보세요.',
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 22, 4),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _allSelected,
                        onChanged: _purchasable.isEmpty ? null : (_) => _toggleSelectAll(),
                        activeColor: AppColors.ink,
                      ),
                      const Text('구매 가능 상품 모두 선택', style: TextStyle(fontSize: 12)),
                      const Spacer(),
                      Text('${_products.length}개', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 22, 16),
                    itemCount: _products.length,
                    itemBuilder: (ctx, idx) {
                      final product = _products[idx];
                      final isSelected = _selected.contains(product.id);
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
                        child: Row(
                          children: [
                            Checkbox(
                              value: isSelected,
                              onChanged: product.purchasable ? (_) => _toggleSelect(product) : null,
                              activeColor: AppColors.ink,
                            ),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(13),
                              child: ProductImage(product.imageUrl, width: 76, height: 76, cacheSize: 200),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(product.name,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 5),
                                  if (product.purchasable) ...[
                                    Text('${formatter.format(product.price)}원',
                                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                                    if (isSelected)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: OutlinedButton(
                                          onPressed: () => _showSizePicker(product),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 30),
                                            padding: const EdgeInsets.symmetric(horizontal: 10),
                                            textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 11),
                                          ),
                                          child: Text(_selectedSizes[product.id] == null
                                              ? '사이즈 선택'
                                              : '사이즈 ${_selectedSizes[product.id]}'),
                                        ),
                                      ),
                                  ] else
                                    const Text('코디 참고 · 구매 불가', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '찜 해제',
                              onPressed: () => _removeFromWishlist(product),
                              icon: const Icon(Icons.favorite_rounded, color: AppColors.success),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (_selected.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
                    decoration: const BoxDecoration(
                      color: AppColors.paper,
                      border: Border(top: BorderSide(color: AppColors.line)),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${_selected.length}개 선택', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                                Text('${formatter.format(_selectedSubtotal)}원',
                                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: _addSelectedToCart,
                            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                            icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                            label: const Text('장바구니 담기'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

// ============================================================
// 🛒 CartCheckoutScreen — 장바구니 결제 화면
// ============================================================
class CartCheckoutScreen extends StatefulWidget {
  final List<CartItem> cartItems;
  final void Function({
    required String payMethod,
    required String deliveryMethod,
  })
  onPlaceOrder;

  const CartCheckoutScreen({
    super.key,
    required this.cartItems,
    required this.onPlaceOrder,
  });

  @override
  State<CartCheckoutScreen> createState() => _CartCheckoutScreenState();
}

class _CartCheckoutScreenState extends State<CartCheckoutScreen> {
  String _deliveryMethod = '일반배송';
  String _payMethod = '신용카드';
  bool _agreed = false;
  final List<String> _payMethods = ['신용카드', '카카오페이', '네이버페이', '무통장입금'];
  static const _payIcons = {
    '신용카드': Icons.credit_card_rounded,
    '카카오페이': Icons.chat_bubble_outline_rounded,
    '네이버페이': Icons.account_balance_wallet_outlined,
    '무통장입금': Icons.account_balance_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat('#,###');
    final subtotal = widget.cartItems.fold<int>(0, (sum, item) => sum + item.product.price * item.quantity);
    final shipping = subtotal >= 50000 ? 0 : 3000;
    final total = subtotal + shipping;

    return Scaffold(
      appBar: AppBar(title: const Text('주문 · 결제')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
        children: [
          _section(
            '주문 상품 ${widget.cartItems.length}개',
            Column(
              children: [
                for (final item in widget.cartItems)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: ProductImage(item.product.imageUrl, width: 58, height: 58, cacheSize: 160),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.product.name,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 2),
                              Text('${item.size} · ${item.quantity}개', style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                            ],
                          ),
                        ),
                        Text('${formatter.format(item.product.price * item.quantity)}원',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _section(
            '배송',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.md)),
                  child: const Row(
                    children: [
                      Icon(Icons.place_outlined, size: 18, color: AppColors.muted),
                      SizedBox(width: 8),
                      Expanded(child: Text('배송지 관리는 준비 중이에요', style: TextStyle(fontSize: 12, color: AppColors.muted))),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _choices(['일반배송', '빠른배송'], _deliveryMethod, (m) => setState(() => _deliveryMethod = m)),
              ],
            ),
          ),
          _section(
            '결제 수단',
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 3.1,
              children: [
                for (final m in _payMethods)
                  Semantics(
                    selected: _payMethod == m,
                    button: true,
                    child: Material(
                      color: _payMethod == m ? AppColors.ink : AppColors.paper,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        side: BorderSide(color: _payMethod == m ? AppColors.ink : AppColors.line),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () => setState(() => _payMethod = m),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(_payIcons[m], size: 17, color: _payMethod == m ? AppColors.accent : AppColors.muted),
                            const SizedBox(width: 7),
                            Text(m,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _payMethod == m ? AppColors.paper : AppColors.ink,
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppColors.surfaceWarm, borderRadius: BorderRadius.circular(AppRadius.lg)),
            child: Column(
              children: [
                _row('상품 금액', '${formatter.format(subtotal)}원'),
                const SizedBox(height: 8),
                _row('배송비', shipping == 0 ? '무료' : '${formatter.format(shipping)}원'),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),
                Row(
                  children: [
                    const Expanded(child: Text('총 결제금액', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                    Text('${formatter.format(total)}원', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          CheckboxListTile(
            value: _agreed,
            onChanged: (v) => setState(() => _agreed = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: AppColors.ink,
            dense: true,
            title: const Text('주문 내용을 확인했으며, 구매에 동의합니다.', style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 57,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 15, fontWeight: FontWeight.w800),
              ),
              onPressed: _agreed
                  ? () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PaymentScreen(
                            payMethod: _payMethod,
                            totalAmount: total,
                            deliveryMethod: _deliveryMethod,
                            cartItems: widget.cartItems,
                            onPlaceOrder: widget.onPlaceOrder,
                          ),
                        ),
                      )
                  : null,
              child: Text(_agreed ? '${formatter.format(total)}원 결제하기' : '구매 동의가 필요해요'),
            ),
          ),
        ],
      ),
    );
  }

  /// 제목 + 내용 + 하단 구분선으로 이루어진 섹션
  Widget _section(String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.only(bottom: 20),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _choices(List<String> options, String value, ValueChanged<String> onSelect) {
    return Wrap(
      spacing: 7,
      children: [
        for (final o in options)
          ChoiceChip(
            label: Text(o),
            selected: o == value,
            showCheckmark: false,
            onSelected: (_) => onSelect(o),
            labelStyle: TextStyle(
              fontSize: 12,
              color: o == value ? AppColors.paper : AppColors.muted,
              fontWeight: o == value ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
      ],
    );
  }

  Widget _row(String label, String value) => Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted))),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      );
}

// ============================================================
// 💳 PaymentScreen — 결제 수단별 입력 화면
// ============================================================
class PaymentScreen extends StatefulWidget {
  final String payMethod;
  final int totalAmount;
  final String deliveryMethod;
  final List<CartItem> cartItems;
  final void Function({
    required String payMethod,
    required String deliveryMethod,
  })
  onPlaceOrder;

  const PaymentScreen({
    super.key,
    required this.payMethod,
    required this.totalAmount,
    required this.deliveryMethod,
    required this.cartItems,
    required this.onPlaceOrder,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  // 신용카드 컨트롤러
  final _cardNumberCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController();
  final _cvcCtrl = TextEditingController();
  final _cardNameCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  // 무통장입금 입금자명
  final _depositorCtrl = TextEditingController();

  bool _processing = false;

  @override
  void dispose() {
    _cardNumberCtrl.dispose();
    _expiryCtrl.dispose();
    _cvcCtrl.dispose();
    _cardNameCtrl.dispose();
    _depositorCtrl.dispose();
    super.dispose();
  }

  // 카드번호 자동 포맷 (XXXX-XXXX-XXXX-XXXX)
  String _formatCardNumber(String value) {
    final digits = value.replaceAll('-', '').replaceAll(' ', '');
    final buffer = StringBuffer();
    for (int i = 0; i < digits.length && i < 16; i++) {
      if (i > 0 && i % 4 == 0) buffer.write('-');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  // 유효기간 자동 포맷 (MM/YY)
  String _formatExpiry(String value) {
    final digits = value.replaceAll('/', '');
    if (digits.length >= 2) {
      return '${digits.substring(0, 2)}/${digits.substring(2)}';
    }
    return digits;
  }

  Future<void> _processPayment() async {
    setState(() => _processing = true);

    // 결제 처리 애니메이션 (1.8초)
    await Future.delayed(const Duration(milliseconds: 1800));

    if (!mounted) return;

    // 주문 생성
    widget.onPlaceOrder(
      payMethod: widget.payMethod,
      deliveryMethod: widget.deliveryMethod,
    );

    setState(() => _processing = false);

    // 결제 완료 화면으로 이동 (뒤로 못 가도록 pushReplacement)
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => PaymentSuccessScreen(
          totalAmount: widget.totalAmount,
          payMethod: widget.payMethod,
          itemCount: widget.cartItems.length,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat('#,###');

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(title: Text(widget.payMethod)),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
            child: _buildPaymentUI(formatter),
          ),
        ),

        // 결제 처리 중 오버레이
        if (_processing)
          Container(
            color: AppColors.ink.withValues(alpha: 0.6),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 40,
                  vertical: 32,
                ),
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 48,
                      height: 48,
                      child: CircularProgressIndicator(
                        color: AppColors.accentStrong,
                        strokeWidth: 3,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '${widget.payMethod} 결제 처리 중...',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${formatter.format(widget.totalAmount)}원',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '잠시만 기다려주세요',
                      style: TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPaymentUI(NumberFormat formatter) {
    switch (widget.payMethod) {
      case '신용카드':
        return _buildCreditCardUI(formatter);
      case '카카오페이':
        return _buildKakaoPayUI(formatter);
      case '네이버페이':
        return _buildNaverPayUI(formatter);
      case '무통장입금':
        return _buildBankTransferUI(formatter);
      default:
        return _buildCreditCardUI(formatter);
    }
  }

  // ── 신용카드 UI ──────────────────────────────
  Widget _buildCreditCardUI(NumberFormat formatter) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 카드 프리뷰
          Container(
            width: double.infinity,
            height: 190,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.ink,
              gradient: const RadialGradient(
                center: Alignment(1.15, -1.3),
                radius: 0.75,
                colors: [AppColors.accent, AppColors.accent, AppColors.ink],
                stops: [0, 0.62, 0.63],
              ),
              borderRadius: BorderRadius.circular(AppRadius.xl),
              boxShadow: kSoftShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'WEATHER STYLE',
                      style: TextStyle(
                        color: AppColors.onImageMuted,
                        fontSize: 12,
                        letterSpacing: 2,
                      ),
                    ),
                    const Icon(Icons.wb_sunny_outlined, color: AppColors.ink, size: 26),
                  ],
                ),
                // 카드 칩
                Container(
                  width: 38,
                  height: 28,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _cardNumberCtrl.text.isEmpty
                          ? '•••• - •••• - •••• - ••••'
                          : _cardNumberCtrl.text,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        letterSpacing: 2,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _cardNameCtrl.text.isEmpty
                              ? 'CARDHOLDER NAME'
                              : _cardNameCtrl.text.toUpperCase(),
                          style: const TextStyle(
                            color: AppColors.onImageMuted,
                            fontSize: 12,
                            letterSpacing: 1,
                          ),
                        ),
                        Text(
                          _expiryCtrl.text.isEmpty ? 'MM/YY' : _expiryCtrl.text,
                          style: const TextStyle(
                            color: AppColors.onImageMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 28),

          // 결제 금액
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.surfaceWarm,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('결제 금액', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                Text(
                  '${formatter.format(widget.totalAmount)}원',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // 카드 번호
          _fieldLabel('카드 번호'),
          TextFormField(
            controller: _cardNumberCtrl,
            keyboardType: TextInputType.number,
            maxLength: 19,
            decoration: _inputDecoration('0000 - 0000 - 0000 - 0000'),
            onChanged: (v) {
              final formatted = _formatCardNumber(v);
              if (formatted != v) {
                _cardNumberCtrl.value = TextEditingValue(
                  text: formatted,
                  selection: TextSelection.collapsed(offset: formatted.length),
                );
              }
              setState(() {});
            },
            validator: (v) {
              if (v == null || v.replaceAll('-', '').length < 16) {
                return '카드 번호 16자리를 입력해주세요';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          // 유효기간 + CVC
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel('유효기간'),
                    TextFormField(
                      controller: _expiryCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 5,
                      decoration: _inputDecoration('MM/YY'),
                      onChanged: (v) {
                        final clean = v.replaceAll('/', '');
                        final formatted = _formatExpiry(clean);
                        if (formatted != v) {
                          _expiryCtrl.value = TextEditingValue(
                            text: formatted,
                            selection: TextSelection.collapsed(
                              offset: formatted.length,
                            ),
                          );
                        }
                        setState(() {});
                      },
                      validator: (v) {
                        if (v == null || v.length < 5) return '유효기간을 입력해주세요';
                        return null;
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel('CVC'),
                    TextFormField(
                      controller: _cvcCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 3,
                      obscureText: true,
                      decoration: _inputDecoration('000'),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        if (v == null || v.length < 3) return 'CVC 3자리';
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 카드 소유자명
          _fieldLabel('카드 소유자명'),
          TextFormField(
            controller: _cardNameCtrl,
            textCapitalization: TextCapitalization.characters,
            decoration: _inputDecoration('홍길동'),
            onChanged: (_) => setState(() {}),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return '소유자명을 입력해주세요';
              return null;
            },
          ),

          const SizedBox(height: 36),
          _payButton(formatter, () {
            if (_formKey.currentState!.validate()) _processPayment();
          }),
        ],
      ),
    );
  }

  // ── 카카오페이 UI ────────────────────────────
  Widget _buildKakaoPayUI(NumberFormat formatter) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 카카오페이 헤더
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: const Color(0xFFFEE500),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              const Text(
                'kakao pay',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF3C1E1E),
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '${formatter.format(widget.totalAmount)}원',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF3C1E1E),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '카카오페이로 결제',
                style: TextStyle(fontSize: 14, color: Color(0xFF3C1E1E)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        _infoCard(
          Icons.security_outlined,
          '안전한 간편결제',
          '카카오페이는 금융위원회 허가 전자금융업자로\n안전하게 결제가 이루어집니다.',
        ),
        const SizedBox(height: 12),
        _infoCard(
          Icons.speed_outlined,
          '빠른 결제',
          '카카오톡 앱에서 바로 승인되며\n결제 완료까지 3초면 충분합니다.',
        ),

        const SizedBox(height: 36),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFEE500),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _processPayment,
            child: Text(
              '${formatter.format(widget.totalAmount)}원 카카오페이로 결제',
              style: const TextStyle(
                color: Color(0xFF3C1E1E),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── 네이버페이 UI ────────────────────────────
  Widget _buildNaverPayUI(NumberFormat formatter) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: const Color(0xFF03C75A),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              const Text(
                'NAVER Pay',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '${formatter.format(widget.totalAmount)}원',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '네이버페이로 결제',
                style: TextStyle(fontSize: 14, color: AppColors.onImageMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        _infoCard(
          Icons.account_balance_wallet_outlined,
          '포인트 적립',
          '네이버페이 결제 시 최대 2% 포인트가\n자동으로 적립됩니다.',
        ),
        const SizedBox(height: 12),
        _infoCard(
          Icons.verified_outlined,
          '구매 보호',
          '네이버 쇼핑 구매 보호 서비스로\n안심하고 결제하실 수 있습니다.',
        ),

        const SizedBox(height: 36),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF03C75A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _processPayment,
            child: Text(
              '${formatter.format(widget.totalAmount)}원 네이버페이로 결제',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── 무통장입금 UI ────────────────────────────
  Widget _buildBankTransferUI(NumberFormat formatter) {
    final deadline = DateTime.now().add(const Duration(days: 1));
    final deadlineStr =
        '${deadline.month}월 ${deadline.day}일 ${deadline.hour.toString().padLeft(2, '0')}:${deadline.minute.toString().padLeft(2, '0')}까지';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 입금 금액
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            children: [
              const Text(
                '입금하실 금액',
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              Text(
                '${formatter.format(widget.totalAmount)}원',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.red[50],
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '⏰ $deadlineStr',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.red[700],
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 계좌 정보
        const Text(
          '입금 계좌 정보',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _bankRow('은행', '신한은행'),
              const Divider(height: 20, color: AppColors.line),
              _bankRow('계좌번호', '110-513-274839'),
              const Divider(height: 20, color: AppColors.line),
              _bankRow('예금주', 'WeatherStyle'),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // 입금자명
        _fieldLabel('입금자명'),
        TextFormField(
          controller: _depositorCtrl,
          decoration: _inputDecoration('입금자 이름을 입력해주세요'),
        ),
        const SizedBox(height: 12),

        // 안내사항
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.amber[50],
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '📌 입금 안내',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              SizedBox(height: 6),
              Text(
                '• 입금자명과 주문자 이름이 다를 경우 확인이 지연될 수 있습니다.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              Text(
                '• 기한 내 미입금 시 주문이 자동 취소됩니다.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              Text(
                '• 입금 확인 후 상품 준비가 시작됩니다.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),

        const SizedBox(height: 36),
        _payButton(formatter, _processPayment, label: '입금 완료 확인'),
      ],
    );
  }

  // ── 공통 위젯들 ──────────────────────────────
  Widget _payButton(
    NumberFormat formatter,
    VoidCallback onTap, {
    String? label,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 57,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 15, fontWeight: FontWeight.w800),
        ),
        onPressed: onTap,
        child: Text(label ?? '${formatter.format(widget.totalAmount)}원 결제하기'),
      ),
    );
  }

  Widget _fieldLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted),
    ),
  );

  /// 테마의 입력창 스타일(surface 배경·line 테두리·ink 포커스)을 그대로 쓰고 글자 수 표시만 숨긴다
  InputDecoration _inputDecoration(String hint) => InputDecoration(hintText: hint, counterText: '');

  Widget _infoCard(IconData icon, String title, String desc) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Row(
      children: [
        Icon(icon, size: 24, color: AppColors.muted),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                desc,
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _bankRow(String label, String value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      Text(
        value,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      ),
    ],
  );
}

// ============================================================
// 🎉 PaymentSuccessScreen — 결제 완료 화면
// ============================================================
class PaymentSuccessScreen extends StatefulWidget {
  final int totalAmount;
  final String payMethod;
  final int itemCount;

  const PaymentSuccessScreen({
    super.key,
    required this.totalAmount,
    required this.payMethod,
    required this.itemCount,
  });

  @override
  State<PaymentSuccessScreen> createState() => _PaymentSuccessScreenState();
}

class _PaymentSuccessScreenState extends State<PaymentSuccessScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;

  final String _orderId =
      'WS${DateTime.now().year}${DateTime.now().month.toString().padLeft(2, '0')}${DateTime.now().day.toString().padLeft(2, '0')}${DateTime.now().millisecondsSinceEpoch % 1000}';

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _scaleAnim = CurvedAnimation(parent: _controller, curve: Curves.elasticOut);
    _fadeAnim = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat('#,###');
    final estimatedDate = DateTime.now().add(const Duration(days: 3));

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),

              // 체크 아이콘 애니메이션
              ScaleTransition(
                scale: _scaleAnim,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(32),
                    boxShadow: const [BoxShadow(color: Color(0x330284C7), blurRadius: 40, offset: Offset(0, 16))],
                  ),
                  child: const Icon(Icons.check_rounded, color: AppColors.ink, size: 56),
                ),
              ),

              const SizedBox(height: 28),

              FadeTransition(
                opacity: _fadeAnim,
                child: Column(
                  children: [
                    Text('결제가 완료됐어요', style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    Text(
                      '${formatter.format(widget.totalAmount)}원이 ${widget.payMethod}로\n정상 결제되었습니다.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.muted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 40),

              // 주문 정보 카드
              FadeTransition(
                opacity: _fadeAnim,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWarm,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Column(
                    children: [
                      _successRow('주문번호', _orderId),
                      const SizedBox(height: 12),
                      _successRow(
                        '결제 금액',
                        '${formatter.format(widget.totalAmount)}원',
                      ),
                      const SizedBox(height: 12),
                      _successRow('결제 수단', widget.payMethod),
                      const SizedBox(height: 12),
                      _successRow('주문 상품', '${widget.itemCount}개'),
                      const SizedBox(height: 12),
                      _successRow(
                        '배송 예정일',
                        '${estimatedDate.month}월 ${estimatedDate.day}일 (${_weekday(estimatedDate.weekday)})',
                      ),
                    ],
                  ),
                ),
              ),

              const Spacer(),

              // 버튼
              FadeTransition(
                opacity: _fadeAnim,
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 57,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                          textStyle: const TextStyle(fontFamily: 'NotoSansKR', fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        onPressed: () {
                          // 마이페이지 주문/배송 조회로 이동
                          // 스택을 모두 비우고 홈으로
                          Navigator.of(
                            context,
                          ).popUntil((route) => route.isFirst);
                        },
                        child: const Text('주문 내역 확인하기'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                        ),
                        onPressed: () {
                          Navigator.of(
                            context,
                          ).popUntil((route) => route.isFirst);
                        },
                        child: const Text('계속 쇼핑하기', style: TextStyle(fontSize: 15)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _successRow(String label, String value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      Text(
        value,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ],
  );

  String _weekday(int w) {
    const days = ['월', '화', '수', '목', '금', '토', '일'];
    return '${days[w - 1]}요일';
  }
}

// ============================================================
// 🔍 OrderDetailScreen — 주문 상세 + 배송 추적 타임라인
// ============================================================
class OrderDetailScreen extends StatelessWidget {
  final Order order;
  const OrderDetailScreen({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat('#,###');
    final steps = [
      _TrackingStep(
        label: '주문완료',
        desc: '주문이 접수되었습니다.',
        icon: Icons.check_circle_outline,
        date: order.orderedAt,
        done: true,
      ),
      _TrackingStep(
        label: '상품준비중',
        desc: '판매자가 상품을 준비하고 있습니다.',
        icon: Icons.inventory_2_outlined,
        date: order.orderedAt.add(const Duration(hours: 12)),
        done: order.status.index >= 1,
      ),
      _TrackingStep(
        label: '배송중',
        desc: '상품이 출발했습니다.',
        icon: Icons.local_shipping_outlined,
        date: order.orderedAt.add(const Duration(days: 1)),
        done: order.status.index >= 2,
      ),
      _TrackingStep(
        label: '배송완료',
        desc: '상품이 도착했습니다.',
        icon: Icons.home_outlined,
        date: order.orderedAt.add(const Duration(days: 3)),
        done: order.status.index >= 3,
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('주문 상세')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
        children: [
          // ── 주문 상태 헤더 ──
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surfaceWarm,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: order.statusColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    order.status == OrderStatus.delivered
                        ? Icons.check_circle
                        : order.status == OrderStatus.shipping
                        ? Icons.local_shipping
                        : order.status == OrderStatus.preparing
                        ? Icons.inventory_2
                        : Icons.receipt_long,
                    color: order.statusColor,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.statusText,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: order.statusColor,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        order.status == OrderStatus.shipping
                            ? '운송장번호: ${order.trackingNumber}'
                            : order.status == OrderStatus.delivered
                            ? '배송이 완료되었습니다.'
                            : order.status == OrderStatus.preparing
                            ? '판매자가 상품을 준비중입니다.'
                            : '주문이 정상적으로 접수되었습니다.',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // ── 배송 추적 타임라인 ──
          _sectionTitle('배송 추적'),
          const SizedBox(height: 16),
          ...List.generate(steps.length, (i) {
            final step = steps[i];
            final isLast = i == steps.length - 1;
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 타임라인 선 + 점
                  SizedBox(
                    width: 32,
                    child: Column(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: step.done ? AppColors.accentStrong : AppColors.line,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            step.done ? Icons.check : step.icon,
                            color: step.done ? Colors.white : AppColors.subtle,
                            size: 13,
                          ),
                        ),
                        if (!isLast)
                          Expanded(
                            child: Container(
                              width: 2,
                              color: i < order.status.index
                                  ? AppColors.accentStrong
                                  : AppColors.line,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: isLast ? 0 : 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: step.done
                                  ? AppColors.ink
                                  : AppColors.subtle,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            step.done ? step.desc : '대기중',
                            style: TextStyle(
                              fontSize: 13,
                              color: step.done
                                  ? AppColors.muted
                                  : AppColors.line,
                            ),
                          ),
                          if (step.done) ...[
                            const SizedBox(height: 3),
                            Text(
                              DateFormat('yyyy.MM.dd HH:mm').format(step.date),
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 8),
          const Divider(height: 32, color: AppColors.line),

          // ── 주문 정보 ──
          _sectionTitle('주문 정보'),
          const SizedBox(height: 12),
          _infoRow('주문번호', order.id),
          const SizedBox(height: 8),
          _infoRow(
            '주문일시',
            DateFormat('yyyy.MM.dd HH:mm').format(order.orderedAt),
          ),
          const SizedBox(height: 8),
          _infoRow('결제수단', order.payMethod),
          const SizedBox(height: 8),
          _infoRow('배송방법', order.deliveryMethod),
          if (order.status.index >= 2) ...[
            const SizedBox(height: 8),
            _infoRow('운송장번호', order.trackingNumber),
          ],

          const Divider(height: 32, color: AppColors.line),

          // ── 주문 상품 ──
          _sectionTitle('주문 상품 (${order.items.length}개)'),
          const SizedBox(height: 12),
          ...order.items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      '$_baseUrl${item.product.imageUrl}',
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 72,
                        height: 72,
                        color: AppColors.surface,
                        child: const Icon(
                          Icons.image_not_supported_outlined,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.product.brand,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.product.name,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '사이즈: ${item.size} / 수량: ${item.quantity}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${formatter.format(item.product.price * item.quantity)}원',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const Divider(height: 32, color: AppColors.line),

          // ── 결제 금액 ──
          _sectionTitle('결제 금액'),
          const SizedBox(height: 12),
          _infoRow(
            '상품금액',
            '${formatter.format(order.totalPrice - order.shippingFee)}원',
          ),
          const SizedBox(height: 8),
          _infoRow(
            '배송비',
            order.shippingFee == 0
                ? '무료'
                : '${formatter.format(order.shippingFee)}원',
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: AppColors.line),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '총 결제금액',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Text(
                '${formatter.format(order.totalPrice)}원',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.5),
  );

  Widget _infoRow(String label, String value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      Flexible(
        child: Text(
          value,
          style: const TextStyle(fontSize: 13),
          textAlign: TextAlign.right,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}

// ============================================================
// 📋 OrderListScreen — 주문 목록 조회
// ============================================================
class OrderListScreen extends StatelessWidget {
  final List<Order> orders;

  const OrderListScreen({super.key, required this.orders});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('주문 · 배송')),
      body: orders.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.inventory_2_outlined,
                title: '주문 내역이 없어요',
                message: '결제를 완료하면 이곳에서\n배송 상태를 확인할 수 있어요.',
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final order = orders[orders.length - 1 - index];
                return _orderCard(context, order);
              },
            ),
    );
  }

  Widget _orderCard(BuildContext context, Order order) {
    final formatter = NumberFormat('#,###');
    final dateFormatter = DateFormat('yyyy.MM.dd');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.paper,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(17),
        boxShadow: kSoftShadow,
      ),
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => OrderDetailScreen(order: order),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 상품명 + 상태 배지
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      order.representName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        overflow: TextOverflow.ellipsis,
                      ),
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(width: 8),
                  PillTag(order.statusText, background: order.statusColor.withValues(alpha: 0.12), foreground: order.statusColor),
                ],
              ),
              const SizedBox(height: 8),

              // 주문번호 + 주문일시
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '주문번호: ${order.id}',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '주문일: ${dateFormatter.format(order.orderedAt)}',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 12),

              // 구분선
              const Divider(height: 1, color: AppColors.line),
              const SizedBox(height: 12),

              // 총액
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '총액',
                    style: TextStyle(fontSize: 14, color: AppColors.muted),
                  ),
                  Text(
                    '${formatter.format(order.totalPrice)}원',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
