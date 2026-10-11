import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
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
    : (!kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? 'http://10.0.2.2:8000'
        : 'http://127.0.0.1:8000');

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
        return const Color(0xFF2196F3);
      case OrderStatus.preparing:
        return const Color(0xFFFF9800);
      case OrderStatus.shipping:
        return const Color(0xFF9C27B0);
      case OrderStatus.delivered:
        return const Color(0xFF4CAF50);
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

class WeatherStyleApp extends StatelessWidget {
  const WeatherStyleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Weather Style',
      debugShowCheckedModeBanner: false,
      scrollBehavior: _AppScrollBehavior(),
      theme: ThemeData(
        scaffoldBackgroundColor: Colors.white,
        primaryColor: Colors.black,
        colorScheme: const ColorScheme.light(
          primary: Colors.black,
          secondary: Colors.grey,
        ),
        fontFamily: 'Pretendard',
        useMaterial3: true,
      ),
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

  const MainScreen({
    super.key,
    this.token = '',
    this.userName = '',
    this.userEmail = '',
    this.userAge = '20대',
    this.userStyle = '캐주얼',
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
  String _outfitTheme = '';

  // 날씨 상세 데이터 (날씨 탭에서 사용)
  double _humidity = 0.0;
  double _windSpeed = 0.0;

  // 검색
  final _searchController = TextEditingController();
  final _cityController = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = '전체';
  final List<String> _recentSearches = [];
  final List<String> _recentCities = [];
  final List<String> _favoriteCities = [];

  // 장바구니
  final List<CartItem> _cartItems = [];

  // 찜하기
  final Set<String> _wishlist = {};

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
  void addToCart(Product product, String size) {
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${product.name}을(를) 장바구니에 추가했습니다.'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ==========================================
  // 💌 [WISHLIST] 찜하기 기능
  // ==========================================
  void toggleWishlist(Product product) {
    setState(() {
      if (_wishlist.contains(product.id)) {
        _wishlist.remove(product.id);
      } else {
        _wishlist.add(product.id);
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
    for (final product in _recommendedOutfit) {
      addToCart(product, product.sizes.isNotEmpty ? product.sizes.first : 'F');
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${_recommendedOutfit.length}개 상품이 장바구니에 추가되었습니다.'),
        duration: const Duration(seconds: 2),
      ),
    );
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

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('스타일 프로필 수정'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedAge,
                decoration: const InputDecoration(labelText: '연령대'),
                items: ['10대', '20대', '30대', '40대', '50대이상']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setDialogState(() => selectedAge = v!),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: selectedStyle,
                decoration: const InputDecoration(labelText: '스타일'),
                items: ['캐주얼', '스트릿', '포멀', '스포티', '미니멀']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setDialogState(() => selectedStyle = v!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.black),
              onPressed: () async {
                Navigator.pop(context);
                await _updateProfile(selectedAge, selectedStyle);
              },
              child: const Text('저장', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _updateProfile(String age, String style) async {
    try {
      final response = await http.put(
        Uri.parse('$_baseUrl/auth/profile'),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'age': age, 'style': style}),
      );
      if (response.statusCode == 200) {
        setState(() {
          _userAge = age;
          _userStyle = style;
        });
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
                  style: const TextStyle(color: Colors.red, fontSize: 13),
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
              style: ElevatedButton.styleFrom(backgroundColor: Colors.black),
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
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('비밀번호가 변경되었습니다.')),
                      );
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
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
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
                    _selectedIndex = 0;
                  });
                }
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('서버와 연결할 수 없습니다.')),
                  );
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
      _buildHomeScreen(), // 0: 홈 (진짜 데이터 연동)
      _buildWeatherScreen(), // 1: 날씨 (진짜 데이터 연동)
      _buildSearchScreen(), // 2: 검색 (준비 중)
      _buildCartScreen(), // 3: 장바구니 (준비 중)
      _buildMyPageScreen(), // 4: 마이 (준비 중)
    ];

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(child: pages[_selectedIndex]),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: Colors.black,
        unselectedItemColor: Colors.grey[400],
        showSelectedLabels: true,
        showUnselectedLabels: true,
        selectedFontSize: 11,
        unselectedFontSize: 11,
        currentIndex: _selectedIndex,
        onTap: _onItemTapped,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: '홈',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.wb_sunny_outlined),
            activeIcon: Icon(Icons.wb_sunny),
            label: '날씨',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.search), label: '검색'),
          BottomNavigationBarItem(
            icon: Icon(Icons.shopping_cart_outlined),
            label: '장바구니',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            label: '마이',
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 🏠 [탭 0] 홈 화면 (OOTD) - 진짜 데이터 연동
  // ==========================================
  Widget _buildHomeScreen() {
    String todayDate = DateFormat('yyyy년 M월 d일').format(DateTime.now());

    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.black),
      );
    }

    if (_errorMessage.isNotEmpty) {
      return Center(
        child: Text(
          _errorMessage,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.red),
        ),
      );
    }

    return RefreshIndicator(
      color: Colors.black,
      onRefresh: fetchWeatherData,
      child: ListView(
        padding: const EdgeInsets.all(20),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "OOTD",
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              IconButton(
                icon: const Icon(Icons.sync),
                onPressed: fetchWeatherData,
              ),
            ],
          ),
          const SizedBox(height: 20),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    todayDate,
                    style: const TextStyle(color: Colors.grey, fontSize: 14),
                  ),
                  Text(
                    _city,
                    style: const TextStyle(color: Colors.grey, fontSize: 14),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "${_temperature.toInt()}°",
                    style: const TextStyle(
                      fontSize: 60,
                      fontWeight: FontWeight.w300,
                      height: 1.0,
                    ),
                  ),
                ],
              ),
              Column(
                children: [
                  const Icon(Icons.wb_sunny_outlined, size: 40),
                  const SizedBox(height: 5),
                  Text(
                    _weatherStatus,
                    style: const TextStyle(fontSize: 14),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 40),

          const Text(
            "오늘의 추천 코디",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          if (_outfitTheme.isNotEmpty)
            Text(
              _outfitTheme,
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
          const SizedBox(height: 16),

          if (_recommendedOutfit.isEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                _ootdImageUrl,
                height: 360,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  height: 360,
                  color: Colors.grey[100],
                  child: const Center(
                    child: Icon(
                      Icons.image_not_supported_outlined,
                      size: 48,
                      color: Colors.grey,
                    ),
                  ),
                ),
              ),
            )
          else
            _buildOutfitCards(),

          const SizedBox(height: 30),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "AI 스타일리스트 추천",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              IconButton(
                icon: const Icon(
                  Icons.refresh,
                  color: Colors.black87,
                  size: 20,
                ),
                onPressed: _isLoading ? null : _getNewRecommendation,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: "다른 추천 보기",
              ),
            ],
          ),
          const SizedBox(height: 15),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.auto_awesome,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    if (_isLoading)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          _aiRecommendation,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            height: 1.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // 옷 조합 추천 아이템 카드
  // ==========================================
  // 👗 AI 코디 아이템 카드 위젯
  // ==========================================
  Widget _buildOutfitCards() {
    final formatter = NumberFormat('#,###');
    final categoryIcons = {
      '상의': Icons.checkroom_outlined,
      '하의': Icons.accessibility_new_outlined,
      '아우터': Icons.layers_outlined,
      '신발': Icons.directions_walk_outlined,
      '악세서리': Icons.watch_outlined,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 240,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: _recommendedOutfit.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final product = _recommendedOutfit[i];
              final isWished = _wishlist.contains(product.id);
              return GestureDetector(
                onTap: () => _showProductDetail(product),
                child: Container(
                  width: 150,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.black12),
                    color: Colors.white,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(12),
                            ),
                            child: Image.network(
                              '$_baseUrl${product.imageUrl}',
                              height: 140,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              cacheWidth: 300,
                              cacheHeight: 300,
                              errorBuilder: (_, _, _) => Container(
                                height: 140,
                                color: Colors.grey[100],
                                child: const Center(
                                  child: Icon(
                                    Icons.image_not_supported_outlined,
                                    color: Colors.grey,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    categoryIcons[product.category] ??
                                        Icons.category_outlined,
                                    color: Colors.white,
                                    size: 11,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    product.category,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: GestureDetector(
                              onTap: () {
                                toggleWishlist(product);
                                setState(() {});
                              },
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  isWished
                                      ? Icons.favorite
                                      : Icons.favorite_border,
                                  color: isWished ? Colors.red : Colors.grey,
                                  size: 16,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.brand,
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.grey,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              product.name,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${formatter.format(product.price)}원',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Builder(
          builder: (_) {
            final total = _recommendedOutfit.fold<int>(
              0,
              (sum, p) => sum + p.price,
            );
            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '코디 전체 합계',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      Text(
                        '${formatter.format(total)}원',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Colors.black26),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _fetchOutfitProducts(_temperature, _weatherStatus),
                  icon: const Icon(
                    Icons.refresh,
                    size: 16,
                    color: Colors.black87,
                  ),
                  label: const Text(
                    '다른 코디',
                    style: TextStyle(fontSize: 13, color: Colors.black87),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _addOutfitToCart(),
                  icon: const Icon(
                    Icons.shopping_cart_outlined,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text(
                    '전체 담기',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  // ==========================================
  // ☀️ [탭 1] 날씨 상세 화면 - 진짜 데이터 연동
  // ==========================================
  Widget _buildWeatherScreen() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.black),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // 도시 검색 섹션
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '도시 검색',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            // 도시 입력 필드
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _cityController,
                    decoration: InputDecoration(
                      hintText: '도시명 입력 (예: Seoul)',
                      hintStyle:
                          const TextStyle(color: Colors.grey, fontSize: 14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () {
                    final city = _cityController.text.trim();
                    if (city.isNotEmpty) {
                      _saveCityToPreferences(city);
                      setState(() => _city = city);
                      fetchWeatherData();
                      _cityController.clear();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  child: const Text('검색'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // 즐겨찾기 도시
            if (_favoriteCities.isNotEmpty) ...[
              const Text(
                '즐겨찾기',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _favoriteCities
                    .map((city) => GestureDetector(
                          onLongPress: () =>
                              _toggleFavoriteCity(city),
                          onTap: () {
                            _saveCityToPreferences(city);
                            setState(() => _city = city);
                            fetchWeatherData();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star,
                                  color: Colors.white,
                                  size: 14,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  city,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 12),
            ],
            // 최근 검색 도시
            if (_recentCities.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '최근 검색',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _recentCities.clear()),
                    child: const Text(
                      '전체삭제',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: _recentCities
                    .map((city) => GestureDetector(
                          onTap: () {
                            _saveCityToPreferences(city);
                            setState(() => _city = city);
                            fetchWeatherData();
                          },
                          onLongPress: () =>
                              _toggleFavoriteCity(city),
                          child: Chip(
                            label: Text(city),
                            onDeleted: () =>
                                setState(() => _recentCities.remove(city)),
                          ),
                        ))
                    .toList(),
              ),
            ],
          ],
        ),
        const Divider(height: 40, color: Colors.black12),

        const Text(
          "날씨",
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        Text(
          _city,
          style: const TextStyle(color: Colors.grey, fontSize: 14),
        ), // ⭐️ 진짜 도시명
        const SizedBox(height: 30),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "${_temperature.toInt()}°",
                  style: const TextStyle(
                    fontSize: 70,
                    fontWeight: FontWeight.w300,
                    height: 1.0,
                  ),
                ), // ⭐️ 진짜 온도
                Text(
                  _weatherStatus,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ), // ⭐️ 진짜 날씨 상태
                const Text(
                  "체감 29°",
                  style: TextStyle(color: Colors.grey, fontSize: 14),
                ), // (체감온도는 추후 구현 가능)
              ],
            ),
            const Icon(Icons.wb_sunny_outlined, size: 80),
          ],
        ),
        const SizedBox(height: 40),

        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          childAspectRatio: 2.5,
          children: [
            _weatherDetailItem(
              Icons.water_drop_outlined,
              "습도",
              "${_humidity.toInt()}%",
            ), // ⭐️ 진짜 습도!
            _weatherDetailItem(
              Icons.air,
              "풍속",
              "${_windSpeed.toInt()} m/s",
            ), // ⭐️ 진짜 풍속!
            _weatherDetailItem(Icons.visibility_outlined, "가시거리", "10 km"),
            _weatherDetailItem(Icons.speed, "기압", "1013 hPa"),
          ],
        ),

        const Divider(height: 40, color: Colors.black12),

        const Text(
          "대기질",
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 15),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.grey[100],
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "통합 대기질 지수",
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    "42",
                    style: TextStyle(fontSize: 32, fontWeight: FontWeight.w300),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      "좋음",
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                "대기질이 양호합니다. 외출하기 좋은 날씨예요.",
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _weatherDetailItem(IconData icon, String title, String value) {
    return Row(
      children: [
        Icon(icon, color: Colors.grey, size: 24),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
            Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ],
    );
  }

  // --- 나머지 탭 (검색, 장바구니, 마이) 화면은 기존 도면 UI 유지 (데이터 연동 안 함) ---

  Widget _buildSearchScreen() {
    // 검색 결과가 있으면 필터링, 없으면 빈 리스트
    final displayProducts = _searchResults.where((p) {
      final matchCategory =
          _selectedCategory == '전체' || p.category == _selectedCategory;
      return matchCategory;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 상품 검색 섹션
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '상품 검색',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: '상품명 또는 브랜드를 검색해보세요',
                        hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
                        prefixIcon: const Icon(Icons.search, color: Colors.grey),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close, color: Colors.grey),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {
                                    _searchQuery = '';
                                    _searchResults = [];
                                  });
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.grey[100],
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v),
                      onSubmitted: (v) {
                        if (v.trim().isNotEmpty) {
                          searchProducts(v.trim(), 1);
                          setState(() {
                            _recentSearches.remove(v.trim());
                            _recentSearches.insert(0, v.trim());
                            if (_recentSearches.length > 10) {
                              _recentSearches.removeLast();
                            }
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _searchQuery.isEmpty
                        ? null
                        : () {
                            searchProducts(_searchQuery, 1);
                            setState(() {
                              _recentSearches.remove(_searchQuery);
                              _recentSearches.insert(0, _searchQuery);
                              if (_recentSearches.length > 10) {
                                _recentSearches.removeLast();
                              }
                            });
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey[300],
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    child: const Text('검색'),
                  ),
                ],
              ),
              // 서버(네이버 오타변환 API)가 검색어를 교정했을 때 안내
              if (_correctedFrom.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.auto_fix_high,
                        size: 15, color: Colors.grey.shade600),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: TextStyle(
                              fontSize: 13, color: Colors.grey.shade700),
                          children: [
                            TextSpan(
                              text: "'$_lastQuery'",
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const TextSpan(text: ' (으)로 검색했습니다. '),
                            TextSpan(
                              text: "'$_correctedFrom'",
                              style: const TextStyle(
                                  decoration: TextDecoration.lineThrough),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // 카테고리 칩
        SizedBox(
          height: 44,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: _categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final cat = _categories[i];
              final selected = _selectedCategory == cat;
              return GestureDetector(
                onTap: () => setState(() => _selectedCategory = cat),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? Colors.black : Colors.grey[100],
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    cat,
                    style: TextStyle(
                      color: selected ? Colors.white : Colors.black87,
                      fontSize: 13,
                      fontWeight: selected
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        // 최근 검색어 (검색 결과가 없을 때만)
        if (_searchResults.isEmpty && _recentSearches.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '최근 검색어',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
                GestureDetector(
                  onTap: () => setState(() => _recentSearches.clear()),
                  child: Text(
                    '전체삭제',
                    style: TextStyle(fontSize: 12, color: Colors.grey[400]),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: _recentSearches.map((tag) {
                return GestureDetector(
                  onTap: () {
                    _searchController.text = tag;
                    searchProducts(tag, 1);
                    setState(() {
                      _recentSearches.remove(tag);
                      _recentSearches.insert(0, tag);
                    });
                  },
                  child: Chip(
                    label: Text(tag, style: const TextStyle(fontSize: 13)),
                    deleteIcon: const Icon(Icons.close, size: 14),
                    onDeleted: () =>
                        setState(() => _recentSearches.remove(tag)),
                    backgroundColor: Colors.grey[100],
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
        ],

        const SizedBox(height: 8),

        // 상품 그리드 + 로딩 상태
        if (_isSearching)
          Expanded(
            child: Center(
              child: CircularProgressIndicator(color: Colors.grey[600]),
            ),
          )
        else if (displayProducts.isEmpty)
          // 결과가 없어도 근처 매장은 보여줘야 하므로 스크롤 가능한 영역으로 둔다
          Expanded(
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Text(
                      _searchResults.isEmpty
                          ? '검색 결과를 나타낼 상품이 없습니다'
                          : '선택한 카테고리에 상품이 없습니다',
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ),
                ),
                _buildNearbyStoresSection(),
              ],
            ),
          )
        else
          Expanded(
            child: ListView(
              children: [
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.62,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: displayProducts.length,
                  itemBuilder: (_, i) => _buildProductCard(displayProducts[i]),
                ),
                // 페이지네이션 버튼
                if (_currentPage * 20 < _totalCount) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: ElevatedButton(
                      onPressed: () {
                        searchProducts(_lastQuery, _currentPage + 1);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('더보기'),
                    ),
                  ),
                ],
                _buildNearbyStoresSection(),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildProductCard(Product product) {
    final formatter = NumberFormat('#,###');
    final isWishlisted = _wishlist.contains(product.id);
    // product.imageUrl은 이미 백엔드에서 /product-image?url=... 형태로 변환됨
    final imageUrl = '$_baseUrl${product.imageUrl}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            children: [
              GestureDetector(
                onTap: () => _showProductDetail(product),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    cacheWidth: 400,
                    cacheHeight: 600,
                    errorBuilder: (_, _, _) => Container(
                      color: Colors.grey[100],
                      child: const Center(
                        child: Icon(
                          Icons.image_not_supported_outlined,
                          color: Colors.grey,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: () => toggleWishlist(product),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                    child: Icon(
                      isWishlisted ? Icons.favorite : Icons.favorite_outline,
                      color: isWishlisted ? Colors.red : Colors.grey,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          product.brand,
          style: const TextStyle(fontSize: 11, color: Colors.grey),
        ),
        const SizedBox(height: 2),
        Text(
          product.name,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        // 이미지 검색으로 가져온 코디는 가격이 없으므로 가격 대신 안내를 보여준다
        if (product.purchasable)
          Text(
            '${formatter.format(product.price)}원',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
          )
        else
          Row(
            children: [
              Icon(Icons.collections_outlined,
                  size: 13, color: Colors.grey.shade500),
              const SizedBox(width: 4),
              Text(
                '코디 참고',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
      ],
    );
  }

  /// 근처 의류 매장 섹션. 네이버 쇼핑 검색 API 종료로 온라인 구매를 지원할 수
  /// 없게 되어, 대신 오프라인 매장을 안내한다.
  Widget _buildNearbyStoresSection() {
    if (_isLoadingStores) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_nearbyStores.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              const Icon(Icons.storefront_outlined, size: 18),
              const SizedBox(width: 8),
              Text(
                '$_city 근처 의류 매장',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Text(
            '가까운 순으로 보여드려요',
            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
          ),
        ),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          itemCount: _nearbyStores.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final store = _nearbyStores[i];
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.name,
                          style: const TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          store.category,
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          store.address,
                          style: TextStyle(
                              fontSize: 12.5, color: Colors.grey.shade800),
                          maxLines: 2,
                        ),
                        if (store.telephone.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            store.telephone,
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey.shade600),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (store.distanceKm != null) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${store.distanceKm!.toStringAsFixed(1)}km',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  void _showProductDetail(Product product) {
    String? selectedSize;
    final formatter = NumberFormat('#,###');
    final mainContext = context;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (_, setSheetState) => DraggableScrollableSheet(
          initialChildSize: 0.75,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, controller) => Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.all(20),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        '$_baseUrl${product.imageUrl}',
                        height: 280,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        cacheWidth: 600,
                        cacheHeight: 600,
                        errorBuilder: (_, _, _) => Container(
                          height: 280,
                          color: Colors.grey[100],
                          child: const Center(
                            child: Icon(
                              Icons.image_not_supported_outlined,
                              size: 48,
                              color: Colors.grey,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      product.brand,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      product.name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (product.purchasable)
                      Text(
                        '${formatter.format(product.price)}원',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline,
                                size: 16, color: Colors.grey.shade600),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '코디 참고용 이미지입니다. 가격·구매는 지원되지 않습니다.',
                                style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.grey.shade700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 24),
                    if (product.purchasable)
                      const Text(
                        '사이즈',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    // 가격이 없는 코디 참고 이미지는 사이즈 선택·담기를 제공하지 않는다
                    if (product.purchasable) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: product.sizes.map((size) {
                        final selected = selectedSize == size;
                        return GestureDetector(
                          onTap: () => setSheetState(() => selectedSize = size),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: selected ? Colors.black : Colors.white,
                              border: Border.all(
                                color: selected
                                    ? Colors.black
                                    : Colors.grey[300]!,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              size,
                              style: TextStyle(
                                color: selected ? Colors.white : Colors.black87,
                                fontWeight: selected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.black,
                          disabledBackgroundColor: Colors.grey[300],
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: selectedSize == null
                            ? null
                            : () {
                                final existing = _cartItems.indexWhere(
                                  (c) =>
                                      c.product.id == product.id &&
                                      c.size == selectedSize,
                                );
                                if (existing >= 0) {
                                  setState(
                                    () => _cartItems[existing].quantity++,
                                  );
                                } else {
                                  setState(
                                    () => _cartItems.add(
                                      CartItem(
                                        product: product,
                                        size: selectedSize!,
                                      ),
                                    ),
                                  );
                                }
                                Navigator.pop(sheetContext);
                                ScaffoldMessenger.of(mainContext).showSnackBar(
                                  SnackBar(
                                    content: const Text('장바구니에 담았습니다.'),
                                    action: SnackBarAction(
                                      label: '장바구니 보기',
                                      onPressed: () =>
                                          setState(() => _selectedIndex = 3),
                                    ),
                                  ),
                                );
                              },
                        child: Text(
                          selectedSize == null ? '사이즈를 선택해주세요' : '장바구니 담기',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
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

  Widget _buildCartScreen() {
    final formatter = NumberFormat('#,###');
    final subtotal = _cartItems.fold<int>(
      0,
      (sum, item) => sum + item.product.price * item.quantity,
    );
    final shipping = (subtotal == 0 || subtotal >= 50000) ? 0 : 3000;
    final total = subtotal + shipping;

    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.all(20),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '장바구니',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const Divider(height: 1, color: Colors.black12),

        if (_cartItems.isEmpty)
          const Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.shopping_cart_outlined,
                    size: 64,
                    color: Colors.grey,
                  ),
                  SizedBox(height: 16),
                  Text(
                    '장바구니가 비어있습니다.',
                    style: TextStyle(color: Colors.grey, fontSize: 16),
                  ),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                ..._cartItems.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _cartItemCard(item),
                  ),
                ),
                const SizedBox(height: 24),
                const Divider(height: 1, color: Colors.black12),
                const SizedBox(height: 16),
                _priceRow('상품금액', '${formatter.format(subtotal)}원'),
                const SizedBox(height: 12),
                _priceRow(
                  '배송비',
                  shipping == 0 ? '무료' : '${formatter.format(shipping)}원',
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: Colors.black12),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '총 결제금액',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${formatter.format(total)}원',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 55,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: _cartItems.isEmpty
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => CartCheckoutScreen(
                                  cartItems: _cartItems,
                                  onPlaceOrder: ({
                                    required String payMethod,
                                    required String deliveryMethod,
                                  }) {
                                    _placeOrder(
                                      items: _cartItems,
                                      payMethod: payMethod,
                                      deliveryMethod: deliveryMethod,
                                    );
                                  },
                                ),
                              ),
                            ),
                    child: Text(
                      _cartItems.isEmpty
                          ? '장바구니가 비어있습니다'
                          : '${formatter.format(total)}원 결제하기',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cartItemCard(CartItem item) {
    final formatter = NumberFormat('#,###');
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              '$_baseUrl${item.product.imageUrl}',
              width: 80,
              height: 80,
              fit: BoxFit.cover,
              cacheWidth: 160,
              cacheHeight: 160,
              errorBuilder: (_, _, _) => Container(
                width: 80,
                height: 80,
                color: Colors.grey[100],
                child: const Icon(
                  Icons.image_not_supported_outlined,
                  color: Colors.grey,
                ),
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.product.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '사이즈: ${item.size}',
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatter.format(item.product.price)}원',
                  style: const TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.black12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () {
                              if (item.quantity > 1) {
                                setState(() => item.quantity--);
                              } else {
                                setState(() => _cartItems.remove(item));
                              }
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Icon(Icons.remove, size: 16),
                            ),
                          ),
                          Text(
                            '${item.quantity}',
                            style: const TextStyle(fontSize: 14),
                          ),
                          GestureDetector(
                            onTap: () => setState(() => item.quantity++),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Icon(Icons.add, size: 16),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () => setState(() => _cartItems.remove(item)),
                      child: const Icon(
                        Icons.delete_outline,
                        color: Colors.grey,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _priceRow(String title, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: const TextStyle(fontSize: 14, color: Colors.grey)),
        Text(value, style: const TextStyle(fontSize: 15)),
      ],
    );
  }

  Widget _buildMyPageScreen() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          "마이",
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 30),

        Row(
          children: [
            CircleAvatar(
              radius: 35,
              backgroundColor: Colors.black,
              child: Text(
                _userName.isNotEmpty ? _userName[0].toUpperCase() : "?",
                style: const TextStyle(color: Colors.white, fontSize: 24),
              ),
            ),
            const SizedBox(width: 20),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "$_userName님",
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _userEmail,
                  style: TextStyle(fontSize: 14, color: Colors.grey[400]),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 40),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _myStatItem("연령대", _userAge),
            _myStatItem("스타일", _userStyle),
            _myStatItem("등급", "일반"),
          ],
        ),
        const SizedBox(height: 30),
        const Divider(height: 1, color: Colors.black12),
        const SizedBox(height: 20),

        const Text("쇼핑 정보", style: TextStyle(fontSize: 14, color: Colors.grey)),
        const SizedBox(height: 10),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.checkroom_outlined, color: Colors.black87),
          title: const Text("내 옷장", style: TextStyle(fontSize: 16)),
          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ClosetScreen(token: _token)),
          ),
        ),
        _myMenuTile(
          Icons.inventory_2_outlined,
          "주문/배송 조회",
          badge: _orders.isEmpty ? null : _orders.length.toString(),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => OrderListScreen(orders: _orders),
            ),
          ),
        ),
        _myMenuTile(
          Icons.favorite_border,
          "찜한 상품",
          badge: _wishlist.length.toString(),
          onTap: () {
            final wishlistedProducts = _allProducts
                .where((p) => _wishlist.contains(p.id))
                .toList();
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
          },
        ),
        _myMenuTile(
          Icons.location_on_outlined,
          "배송지 관리",
          onTap: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("아직 구현 중인 기능입니다.")),
          ),
        ),

        const SizedBox(height: 30),

        const Text("설정", style: TextStyle(fontSize: 14, color: Colors.grey)),
        const SizedBox(height: 10),
        _myMenuTile(
          Icons.notifications_none,
          "알림 설정",
          onTap: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("아직 구현 중인 기능입니다.")),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.edit_outlined, color: Colors.black87),
          title: const Text("스타일 프로필 수정", style: TextStyle(fontSize: 16)),
          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: _showEditProfileDialog,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lock_outline, color: Colors.black87),
          title: const Text("비밀번호 변경", style: TextStyle(fontSize: 16)),
          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: _showChangePasswordDialog,
        ),

        const SizedBox(height: 30),
        const Divider(height: 1, color: Colors.black12),
        const SizedBox(height: 10),

        TextButton(
          onPressed: _logout,
          child: const Text(
            "로그아웃",
            style: TextStyle(color: Colors.grey, fontSize: 16),
          ),
        ),
        TextButton(
          onPressed: _showWithdrawDialog,
          child: const Text(
            "회원탈퇴",
            style: TextStyle(color: Colors.red, fontSize: 14),
          ),
        ),
      ],
    );
  }

  Widget _myStatItem(String title, String value) {
    return Column(
      children: [
        Text(title, style: const TextStyle(fontSize: 13, color: Colors.grey)),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  Widget _myMenuTile(
    IconData icon,
    String title, {
    String? badge,
    VoidCallback? onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: Colors.black87),
      title: Row(
        children: [
          Text(title, style: const TextStyle(fontSize: 16)),
          if (badge != null) ...[
            const SizedBox(width: 10),
            CircleAvatar(
              radius: 10,
              backgroundColor: Colors.black,
              child: Text(
                badge,
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ],
        ],
      ),
      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: onTap,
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
  @override
  void initState() {
    super.initState();
    _checkToken();
  }

  Future<void> _checkToken() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    if (token != null) {
      try {
        final response = await http.get(
          Uri.parse('$_baseUrl/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        );
        if (response.statusCode == 200 && mounted) {
          final data = jsonDecode(utf8.decode(response.bodyBytes));
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => MainScreen(
                token: token,
                userName: data['name'],
                userEmail: data['email'],
                userAge: data['age'],
                userStyle: data['style'],
              ),
            ),
          );
          return;
        }
      } catch (_) {}
      await prefs.remove('token');
    }

    if (mounted) {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const MainScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator(color: Colors.black)),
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
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 60),
              const Text(
                'Weather\nStyle',
                style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '날씨에 맞는 오늘의 코디를 추천해드려요.',
                style: TextStyle(color: Colors.grey, fontSize: 14),
              ),
              const SizedBox(height: 50),

              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: '이메일',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '비밀번호',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _login(),
              ),

              if (_errorMessage.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
              ],

              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: _isLoading ? null : _login,
                  child: _isLoading
                      ? const CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        )
                      : const Text(
                          '로그인',
                          style: TextStyle(color: Colors.white, fontSize: 16),
                        ),
                ),
              ),

              const SizedBox(height: 20),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RegisterScreen(
                        returnAfterLogin: widget.returnAfterLogin,
                      ),
                    ),
                  ),
                  child: const Text(
                    '계정이 없으신가요? 회원가입',
                    style: TextStyle(color: Colors.black54),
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
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: const Text(
          '회원가입',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: '이름',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: '이메일',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '비밀번호',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _confirmPasswordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '비밀번호 확인',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 24),

              const Text(
                '연령대',
                style: TextStyle(fontSize: 14, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedAge,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: ['10대', '20대', '30대', '40대', '50대이상']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setState(() => _selectedAge = v!),
              ),
              const SizedBox(height: 16),

              const Text(
                '선호 스타일',
                style: TextStyle(fontSize: 14, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _selectedStyle,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: ['캐주얼', '스트릿', '포멀', '스포티', '미니멀']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setState(() => _selectedStyle = v!),
              ),

              if (_errorMessage.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
              ],

              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: _isLoading ? null : _register,
                  child: _isLoading
                      ? const CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        )
                      : const Text(
                          '가입하기',
                          style: TextStyle(color: Colors.white, fontSize: 16),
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
                color: Colors.grey[300],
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(data['message'] ?? '옷장에 추가됐어요!')),
        );
      } else if (mounted) {
        print('[옷장] 실패 응답: ${response.body}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('업로드 실패 (${response.statusCode})')),
        );
      }
    } catch (e, stack) {
      print('[옷장] 오류 발생: $e');
      print('[옷장] 스택: $stack');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('오류: $e')));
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
            style: ElevatedButton.styleFrom(backgroundColor: Colors.black),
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: const Text(
          '내 옷장',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _isUploading ? null : _pickAndUpload,
        backgroundColor: Colors.black,
        child: _isUploading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : const Icon(Icons.add, color: Colors.white),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Colors.black))
          : Column(
              children: [
                // 카테고리 필터
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: _filterOptions.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final cat = _filterOptions[i];
                      final selected = _filterCategory == cat;
                      return GestureDetector(
                        onTap: () => setState(() => _filterCategory = cat),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: selected ? Colors.black : Colors.grey[100],
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            cat,
                            style: TextStyle(
                              color: selected ? Colors.white : Colors.black87,
                              fontSize: 13,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // 아이템 수
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${filtered.length}개',
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ),
                ),

                // 그리드
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.checkroom_outlined,
                                size: 64,
                                color: Colors.grey,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                _filterCategory == '전체'
                                    ? '옷장이 비어있습니다.'
                                    : '$_filterCategory 카테고리에 옷이 없습니다.',
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 15,
                                ),
                              ),
                              if (_filterCategory == '전체') ...[
                                const SizedBox(height: 8),
                                const Text(
                                  '+ 버튼으로 옷 사진을 추가해보세요.',
                                  style: TextStyle(
                                    color: Colors.grey,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(10, 4, 10, 80),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                childAspectRatio: 0.85,
                                crossAxisSpacing: 6,
                                mainAxisSpacing: 10,
                              ),
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final item = filtered[i];
                            return GestureDetector(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ClothDetailScreen(
                                    item: item,
                                    token: widget.token,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // 이미지 카드
                                  Expanded(
                                    child: Stack(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(6),
                                          child: Image.network(
                                          item['image_url'].startsWith('http')
                                              ? item['image_url']
                                              : '$_baseUrl${item['image_url']}?token=${widget.token}',
                                          fit: BoxFit.cover,
                                          width: double.infinity,
                                          height: double.infinity,
                                          errorBuilder: (_, _, _) => Container(
                                            color: Colors.grey[100],
                                            child: const Center(
                                              child: Icon(
                                                Icons.checkroom_outlined,
                                                color: Colors.grey,
                                                size: 32,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      // 계절 뱃지 (좌상단)
                                      if (item['season'] != null)
                                        Positioned(
                                          top: 4,
                                          left: 4,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withOpacity(
                                                0.65,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                            child: Text(
                                              item['season'],
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 8,
                                              ),
                                            ),
                                          ),
                                        ),
                                      // 삭제 X 버튼 (우상단)
                                      Positioned(
                                        top: 2,
                                        right: 2,
                                        child: GestureDetector(
                                          onTap: () => _deleteItem(item),
                                          child: Container(
                                            width: 24,
                                            height: 24,
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(
                                                alpha: 0.65,
                                              ),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              Icons.close,
                                              color: Colors.white,
                                              size: 14,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 4),
                                // 설명 (제목)
                                Text(
                                  item['description'] ?? '기타',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                    height: 1.2,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                // 색상 · 스타일
                                Text(
                                  '${item['color'] ?? ''} · ${item['style'] ?? ''}',
                                  style: const TextStyle(
                                    fontSize: 8,
                                    color: Colors.grey,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                              ),
                            );
                          },
                        ),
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
    return Scaffold(
      appBar: AppBar(
        title: const Text("옷 상세보기"),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 이미지
            Container(
              width: double.infinity,
              height: 400,
              color: Colors.grey[200],
              child: Image.network(
                item['image_url'].startsWith('http')
                    ? item['image_url']
                    : '$_baseUrl${item['image_url']}?token=$token',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.image, size: 100, color: Colors.grey),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 설명
                  Text(
                    item['description'] ?? '기타',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 정보
                  _infoRow("카테고리", item['category'] ?? '기타'),
                  _infoRow("색상", item['color'] ?? '알 수 없음'),
                  _infoRow("스타일", item['style'] ?? '캐주얼'),
                  _infoRow("계절", item['season'] ?? '사계절'),
                  const SizedBox(height: 30),

                  // 버튼
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () =>
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ClothEditScreen(
                                    item: item,
                                    token: token,
                                  ),
                                ),
                              ),
                          icon: const Icon(Icons.edit),
                          label: const Text("편집"),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.black,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _deleteItem(context),
                          icon: const Icon(Icons.delete),
                          label: const Text("삭제"),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red[400],
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              color: Colors.grey,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("옷이 삭제되었습니다.")),
          );
          Navigator.pop(context, true);
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("삭제 실패: $e")),
          );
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
      appBar: AppBar(
        title: const Text("옷 편집"),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 설명
            const Text(
              "설명",
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _descriptionController,
              onChanged: (value) => _description = value,
              decoration: InputDecoration(
                hintText: "예: 오버핏 셔츠",
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 20),

            // 카테고리
            _buildDropdown("카테고리", _category, _categories, (value) {
              setState(() => _category = value);
            }),
            const SizedBox(height: 16),

            // 색상
            _buildDropdown("색상", _color, _colors, (value) {
              setState(() => _color = value);
            }),
            const SizedBox(height: 16),

            // 스타일
            _buildDropdown("스타일", _style, _styles, (value) {
              setState(() => _style = value);
            }),
            const SizedBox(height: 16),

            // 계절
            _buildDropdown("계절", _season, _seasons, (value) {
              setState(() => _season = value);
            }),
            const SizedBox(height: 30),

            // 버튼
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _saveChanges,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Text("저장"),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.grey[300],
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text("취소"),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdown(
    String label,
    String value,
    List<String> items,
    Function(String) onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey[300]!),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButton<String>(
            isExpanded: true,
            underline: const SizedBox(),
            value: items.contains(value) ? value : items[0],
            items: items
                .map((item) => DropdownMenuItem(
                      value: item,
                      child: Text(item),
                    ))
                .toList(),
            onChanged: (newValue) {
              if (newValue != null) onChanged(newValue);
            },
          ),
        ),
      ],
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("변경사항이 저장되었습니다.")),
        );
        Navigator.pop(context, true);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("저장 실패 (${response.statusCode})")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("오류: $e")),
        );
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
  final void Function(Product, String) onAddToCart;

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
    for (final p in _products) {
      _selected.add(p.id);
      _selectedSizes[p.id] = null;
    }
  }

  bool get _allSelected =>
      _products.isNotEmpty && _selected.length == _products.length;

  void _toggleSelect(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected.addAll(_products.map((p) => p.id));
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
  }

  List<Product> get _selectedWithoutSize => _products
      .where((p) => _selected.contains(p.id) && _selectedSizes[p.id] == null)
      .toList();

  List<Product> get _selectedProducts =>
      _products.where((p) => _selected.contains(p.id)).toList();

  int get _selectedSubtotal =>
      _selectedProducts.fold(0, (sum, p) => sum + p.price);

  Future<void> _showSizePicker(Product product) async {
    String? picked = _selectedSizes[product.id];
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setSS) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              const Text(
                '사이즈를 선택해주세요',
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: product.sizes.map((size) {
                  final sel = picked == size;
                  return GestureDetector(
                    onTap: () => setSS(() => picked = size),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: sel ? Colors.black : Colors.white,
                        border: Border.all(
                          color: sel ? Colors.black : Colors.grey[300]!,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        size,
                        style: TextStyle(
                          color: sel ? Colors.white : Colors.black87,
                          fontWeight: sel ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    disabledBackgroundColor: Colors.grey[300],
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: picked == null
                      ? null
                      : () {
                          setState(() => _selectedSizes[product.id] = picked);
                          Navigator.pop(ctx);
                        },
                  child: Text(
                    picked == null ? '사이즈를 선택해주세요' : '확인',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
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

  void _addSelectedToCart() {
    if (_selectedWithoutSize.isNotEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('사이즈 미선택'),
          content: Text(
            '${_selectedWithoutSize.map((p) => p.name).join(', ')}의 사이즈를 선택해주세요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('확인'),
            ),
          ],
        ),
      );
      return;
    }

    int addedCount = 0;
    for (final product in _selectedProducts) {
      final size = _selectedSizes[product.id];
      if (size != null) {
        widget.onAddToCart(product, size);
        addedCount++;
      }
    }

    if (addedCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$addedCount개의 상품을 장바구니에 추가했습니다.'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat('#,###');

    return Scaffold(
      appBar: AppBar(
        title: const Text('찜한 상품'),
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
      ),
      body: _products.isEmpty
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.favorite_outline,
                    size: 64,
                    color: Colors.grey,
                  ),
                  SizedBox(height: 16),
                  Text(
                    '찜한 상품이 없습니다.',
                    style: TextStyle(color: Colors.grey, fontSize: 16),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: _toggleSelectAll,
                        child: Row(
                          children: [
                            Checkbox(
                              value: _allSelected,
                              onChanged: (_) => _toggleSelectAll(),
                            ),
                            const Text('모두선택'),
                          ],
                        ),
                      ),
                      Text(
                        '${_selected.length}/${_products.length}',
                        style: const TextStyle(fontSize: 14, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Colors.black12),
                Expanded(
                  child: ListView.builder(
                    itemCount: _products.length,
                    itemBuilder: (ctx, idx) {
                      final product = _products[idx];
                      final isSelected = _selected.contains(product.id);
                      final formatter = NumberFormat('#,###');

                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: Colors.grey[200]!,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              value: isSelected,
                              onChanged: (_) => _toggleSelect(product.id),
                            ),
                            const SizedBox(width: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                '$_baseUrl${product.imageUrl}',
                                width: 70,
                                height: 70,
                                fit: BoxFit.cover,
                                cacheWidth: 140,
                                cacheHeight: 140,
                                errorBuilder: (_, __, ___) => Container(
                                  width: 70,
                                  height: 70,
                                  color: Colors.grey[100],
                                  child: const Icon(
                                    Icons.image_not_supported_outlined,
                                    color: Colors.grey,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    product.name,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${formatter.format(product.price)}원',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  if (isSelected)
                                    Row(
                                      children: [
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            backgroundColor: Colors.black,
                                            minimumSize: const Size(0, 0),
                                          ),
                                          onPressed: () =>
                                              _showSizePicker(product),
                                          child: Text(
                                            _selectedSizes[product.id] ?? '사이즈',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        GestureDetector(
                                          onTap: () =>
                                              _removeFromWishlist(product),
                                          child: const Icon(
                                            Icons.delete_outline,
                                            size: 18,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                            GestureDetector(
                              onTap: () => _removeFromWishlist(product),
                              child: const Icon(
                                Icons.favorite,
                                color: Colors.red,
                                size: 24,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (_selected.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: Colors.grey[200]!,
                        ),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              '총액',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey,
                              ),
                            ),
                            Text(
                              '${formatter.format(_selectedSubtotal)}원',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.black,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed:
                                _selected.isEmpty ? null : _addSelectedToCart,
                            child: const Text(
                              '선택한 상품 장바구니에 추가',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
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

  @override
  Widget build(BuildContext context) {
    final formatter = NumberFormat('#,###');
    final subtotal = widget.cartItems.fold<int>(
      0,
      (sum, item) => sum + item.product.price * item.quantity,
    );
    final shipping = subtotal >= 50000 ? 0 : 3000;
    final total = subtotal + shipping;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          '주문/결제',
          style: TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ── 주문 상품 ──
          _sectionTitle('주문 상품 (${widget.cartItems.length}개)'),
          const SizedBox(height: 12),
          ...widget.cartItems.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      '$_baseUrl${item.product.imageUrl}',
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 64,
                        height: 64,
                        color: Colors.grey[100],
                        child: const Icon(
                          Icons.image_not_supported_outlined,
                          color: Colors.grey,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.product.name,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '사이즈: ${item.size} / 수량: ${item.quantity}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                        const SizedBox(height: 2),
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

          const Divider(height: 32, color: Colors.black12),

          // ── 배송지 ──
          _sectionTitle('배송 정보'),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey[50],
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.black12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '배송지 정보 (향후 기능)',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.black26),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    '배송지 선택 (Coming Soon)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.grey,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: ['일반배송', '빠른배송'].map((m) {
              final sel = _deliveryMethod == m;
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GestureDetector(
                  onTap: () => setState(() => _deliveryMethod = m),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: sel ? Colors.black : Colors.white,
                      border: Border.all(
                        color: sel ? Colors.black : Colors.black26,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      m,
                      style: TextStyle(
                        color: sel ? Colors.white : Colors.black87,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const Divider(height: 32, color: Colors.black12),

          // ── 결제 수단 ──
          _sectionTitle('결제 수단'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _payMethods.map((m) {
              final sel = _payMethod == m;
              return GestureDetector(
                onTap: () => setState(() => _payMethod = m),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: sel ? Colors.black : Colors.white,
                    border: Border.all(
                      color: sel ? Colors.black : Colors.black26,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    m,
                    style: TextStyle(
                      color: sel ? Colors.white : Colors.black87,
                      fontSize: 13,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const Divider(height: 32, color: Colors.black12),

          // ── 금액 ──
          _sectionTitle('결제 금액'),
          const SizedBox(height: 12),
          _row('상품금액', '${formatter.format(subtotal)}원'),
          const SizedBox(height: 8),
          _row('배송비', shipping == 0 ? '무료' : '${formatter.format(shipping)}원'),
          const SizedBox(height: 8),
          const Divider(height: 1, color: Colors.black12),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '총 결제금액',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Text(
                '${formatter.format(total)}원',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // ── 동의 ──
          GestureDetector(
            onTap: () => setState(() => _agreed = !_agreed),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: _agreed ? Colors.black : Colors.white,
                    border: Border.all(
                      color: _agreed ? Colors.black : Colors.grey[400]!,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: _agreed
                      ? const Icon(Icons.check, color: Colors.white, size: 15)
                      : null,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    '주문 내용을 확인했으며, 구매에 동의합니다.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),

          // ── 결제하기 ──
          SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _agreed ? Colors.black : Colors.grey[300],
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: _agreed
                  ? () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PaymentScreen(
                            payMethod: _payMethod,
                            totalAmount: total,
                            deliveryMethod: _deliveryMethod,
                            cartItems: widget.cartItems,
                            onPlaceOrder: widget.onPlaceOrder,
                          ),
                        ),
                      );
                    }
                  : null,
              child: Text(
                '${formatter.format(total)}원 결제하기',
                style: TextStyle(
                  color: _agreed ? Colors.white : Colors.grey[500],
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
  );

  Widget _row(String label, String value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(fontSize: 14, color: Colors.grey)),
      Text(value, style: const TextStyle(fontSize: 14)),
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
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.black),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              widget.payMethod,
              style: const TextStyle(
                color: Colors.black,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: _buildPaymentUI(formatter),
          ),
        ),

        // 결제 처리 중 오버레이
        if (_processing)
          Container(
            color: Colors.black.withValues(alpha: 0.6),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 40,
                  vertical: 32,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 48,
                      height: 48,
                      child: CircularProgressIndicator(
                        color: Colors.black,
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
                      style: TextStyle(fontSize: 13, color: Colors.grey),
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
              gradient: const LinearGradient(
                colors: [Color(0xFF1a1a1a), Color(0xFF3d3d3d)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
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
                        color: Colors.white70,
                        fontSize: 12,
                        letterSpacing: 2,
                      ),
                    ),
                    Container(
                      width: 40,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Colors.amber,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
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
                            color: Colors.white70,
                            fontSize: 12,
                            letterSpacing: 1,
                          ),
                        ),
                        Text(
                          _expiryCtrl.text.isEmpty ? 'MM/YY' : _expiryCtrl.text,
                          style: const TextStyle(
                            color: Colors.white70,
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
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey[50],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('결제 금액', style: TextStyle(color: Colors.grey)),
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
                style: TextStyle(fontSize: 14, color: Colors.white70),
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
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            children: [
              const Text(
                '입금하실 금액',
                style: TextStyle(fontSize: 13, color: Colors.grey),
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
            border: Border.all(color: Colors.black12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _bankRow('은행', '신한은행'),
              const Divider(height: 20, color: Colors.black12),
              _bankRow('계좌번호', '110-513-274839'),
              const Divider(height: 20, color: Colors.black12),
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
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              Text(
                '• 기한 내 미입금 시 주문이 자동 취소됩니다.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              Text(
                '• 입금 확인 후 상품 준비가 시작됩니다.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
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
      height: 56,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: onTap,
        child: Text(
          label ?? '${formatter.format(widget.totalAmount)}원 결제하기',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
  );

  InputDecoration _inputDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
    filled: true,
    fillColor: Colors.grey[100],
    counterText: '',
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: Colors.black54),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: Colors.red),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: Colors.red),
    ),
  );

  Widget _infoCard(IconData icon, String title, String desc) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.grey[50],
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Colors.black12),
    ),
    child: Row(
      children: [
        Icon(icon, size: 24, color: Colors.black54),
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
                style: const TextStyle(fontSize: 12, color: Colors.grey),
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
      Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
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
                  decoration: const BoxDecoration(
                    color: Colors.black,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 56,
                  ),
                ),
              ),

              const SizedBox(height: 28),

              FadeTransition(
                opacity: _fadeAnim,
                child: Column(
                  children: [
                    const Text(
                      '결제 완료!',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${formatter.format(widget.totalAmount)}원이 ${widget.payMethod}로\n정상 결제되었습니다.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Colors.grey,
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
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.black12),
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
                      height: 52,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          // 마이페이지 주문/배송 조회로 이동
                          // 스택을 모두 비우고 홈으로
                          Navigator.of(
                            context,
                          ).popUntil((route) => route.isFirst);
                        },
                        child: const Text(
                          '주문 내역 확인하기',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.black26),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          Navigator.of(
                            context,
                          ).popUntil((route) => route.isFirst);
                        },
                        child: const Text(
                          '계속 쇼핑하기',
                          style: TextStyle(color: Colors.black87, fontSize: 16),
                        ),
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
      Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          '주문 상세',
          style: TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ── 주문 상태 헤더 ──
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: order.statusColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: order.statusColor.withValues(alpha: 0.3),
              ),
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
                          color: Colors.black54,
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
                            color: step.done ? Colors.black : Colors.grey[200],
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            step.done ? Icons.check : step.icon,
                            color: step.done ? Colors.white : Colors.grey[400],
                            size: 13,
                          ),
                        ),
                        if (!isLast)
                          Expanded(
                            child: Container(
                              width: 2,
                              color: i < order.status.index
                                  ? Colors.black
                                  : Colors.grey[200],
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
                                  ? Colors.black
                                  : Colors.grey[400],
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            step.done ? step.desc : '대기중',
                            style: TextStyle(
                              fontSize: 13,
                              color: step.done
                                  ? Colors.black54
                                  : Colors.grey[300],
                            ),
                          ),
                          if (step.done) ...[
                            const SizedBox(height: 3),
                            Text(
                              DateFormat('yyyy.MM.dd HH:mm').format(step.date),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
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
          const Divider(height: 32, color: Colors.black12),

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

          const Divider(height: 32, color: Colors.black12),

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
                        color: Colors.grey[100],
                        child: const Icon(
                          Icons.image_not_supported_outlined,
                          color: Colors.grey,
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
                            color: Colors.grey,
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
                            color: Colors.grey,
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

          const Divider(height: 32, color: Colors.black12),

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
          const Divider(height: 1, color: Colors.black12),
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
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
  );

  Widget _infoRow(String label, String value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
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
      appBar: AppBar(
        title: const Text('주문/배송 조회'),
        centerTitle: false,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
      ),
      body: orders.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    size: 64,
                    color: Colors.grey[300],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '주문 내역이 없습니다.',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey[500],
                    ),
                  ),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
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
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(8),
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
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: order.statusColor.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      order.statusText,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: order.statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // 주문번호 + 주문일시
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '주문번호: ${order.id}',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '주문일: ${dateFormatter.format(order.orderedAt)}',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              const SizedBox(height: 12),

              // 구분선
              const Divider(height: 1, color: Colors.black12),
              const SizedBox(height: 12),

              // 총액
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '총액',
                    style: TextStyle(fontSize: 14, color: Colors.grey),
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
