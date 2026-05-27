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

// 타임라인 스텝 데이터 클래스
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
