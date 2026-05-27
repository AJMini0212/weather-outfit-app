# Quick Reference Card - Extracted Classes

## Files Generated
1. **EXTRACTED_CLASSES.dart** - Complete ready-to-paste code (1400+ lines)
2. **EXTRACTION_SUMMARY.md** - Detailed documentation of each class
3. **INTEGRATION_GUIDE.md** - Step-by-step integration instructions
4. **QUICK_REFERENCE.md** - This file

---

## The 4 Classes at a Glance

### 1. CartCheckoutScreen
**What**: Checkout/order review screen
**Size**: ~350 lines
**Key Methods**: `_sectionTitle()`, `_row()`
**Key Widgets**: Order items list, delivery method selector, payment method selector, agreement checkbox
**Triggers**: Calls PaymentScreen on "결제하기" button
**Image Fix**: ✅ Uses `'$_baseUrl${item.product.imageUrl}'`

### 2. PaymentScreen  
**What**: Payment form (4 different UIs based on method)
**Size**: ~800 lines
**Key Methods**: 
- `_buildPaymentUI()` - Routes to correct UI
- `_buildCreditCardUI()` - Card form with validation
- `_buildKakaoPayUI()` - Kakao Pay branded screen
- `_buildNaverPayUI()` - Naver Pay branded screen
- `_buildBankTransferUI()` - Bank transfer form
- `_formatCardNumber()`, `_formatExpiry()` - Auto-formatting
- `_processPayment()` - 1.8 second processing animation

**Triggers**: Calls PaymentSuccessScreen on successful payment
**Image Fix**: ✅ Not needed here (CartCheckoutScreen handles it)

### 3. PaymentSuccessScreen
**What**: Order confirmation screen with animated success icon
**Size**: ~220 lines
**Key Methods**: `_successRow()`, `_weekday()`
**Animations**: Scale and fade animations on success icon
**Navigation**: Both buttons call `popUntil((route) => route.isFirst)` to clear stack
**Special**: Auto-generates order ID with timestamp

### 4. OrderDetailScreen
**What**: Order details with shipping timeline
**Size**: ~290 lines
**Key Methods**: `_sectionTitle()`, `_infoRow()`
**Timeline**: 4 steps (주문완료 → 상품준비중 → 배송중 → 배송완료)
**Displays**: Order info, shipping timeline, products, pricing breakdown
**Image Fix**: ✅ Uses `'$_baseUrl${item.product.imageUrl}'`
**Uses**: _TrackingStep data class (included)

---

## Integration Checklist

- [ ] Copy EXTRACTED_CLASSES.dart contents
- [ ] Paste at end of weather_outfit_app/lib/main.dart
- [ ] Add CartCheckoutScreen navigation to checkout button
- [ ] Add OrderDetailScreen navigation to order list
- [ ] Update `onPlaceOrder` callback in CartCheckoutScreen
- [ ] Test CartCheckoutScreen screen renders
- [ ] Test PaymentScreen payment method switching
- [ ] Test PaymentSuccessScreen animation and navigation
- [ ] Test OrderDetailScreen timeline display
- [ ] Test all image URLs load with proxy
- [ ] Test form validation on credit card
- [ ] Test order ID generation format

---

## Key Models Required

```dart
enum OrderStatus { ordered, preparing, shipping, delivered }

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
  
  String get statusText { ... }
  Color get statusColor { ... }
}

class OrderItem {
  final Product product;
  final String size;
  final int quantity;
}

class CartItem {
  final Product product;
  String size;
  int quantity;
}

class Product {
  final String id;
  final String name;
  final String brand;
  final int price;
  final String imageUrl;
  final String category;
  final List<String> sizes;
}
```

---

## Critical Global Constant

```dart
const String _baseUrl = 'https://weatherstyle-backend-773203738037.asia-northeast3.run.app';
```

All image URLs must be formatted as: `'$_baseUrl${product.imageUrl}'`

---

## Important Code Patterns

### Shipping Fee Calculation
```dart
final shipping = subtotal >= 50000 ? 0 : 3000;
```
- Free shipping: ≥ 50,000 won
- Paid shipping: < 50,000 won (3,000 won)

### Payment Processing
```dart
Future<void> _processPayment() async {
  setState(() => _processing = true);
  await Future.delayed(const Duration(milliseconds: 1800));
  if (!mounted) return;
  widget.onPlaceOrder(...);  // Create order
  Navigator.of(context).pushReplacement(...);  // Go to success screen
}
```

### Timeline Building
```dart
List.generate(steps.length, (i) {
  final step = steps[i];
  final isLast = i == steps.length - 1;
  return IntrinsicHeight(
    child: Row(
      children: [
        // Timeline dot
        Container(
          color: step.done ? Colors.black : Colors.grey[200],
        ),
        // Timeline line (if not last)
        if (!isLast) Expanded(child: Container(...))
        // Step details
        Column(...)
      ]
    )
  );
})
```

### Form Validation
```dart
_formKey.currentState!.validate()
```
Returns false if any validator returns non-null string.

### Navigation to Success
```dart
Navigator.of(context).pushReplacement(
  MaterialPageRoute(
    builder: (_) => PaymentSuccessScreen(...)
  )
);
```

### Clear Navigation Stack
```dart
Navigator.of(context).popUntil((route) => route.isFirst);
```

---

## Common Modifications

### Change Free Shipping Threshold
Find in CartCheckoutScreen:
```dart
final shipping = subtotal >= 50000 ? 0 : 3000;
```
Change `50000` to your preferred amount.

### Change Shipping Fee Amount
Same line, change `3000` to your preferred fee.

### Change Available Payment Methods
Find in CartCheckoutScreen:
```dart
final List<String> _payMethods = ['신용카드', '카카오페이', '네이버페이', '무통장입금'];
```

### Change Order ID Format
Find in PaymentSuccessScreen:
```dart
final String _orderId = 'WS${DateTime.now().year}...';
```
Modify the string construction.

### Change Estimated Delivery Days
Find in PaymentSuccessScreen:
```dart
final estimatedDate = DateTime.now().add(const Duration(days: 3));
```
Change `days: 3` to your preferred days.

### Change Card Brand Name
Find in PaymentScreen credit card UI:
```dart
const Text(
  'WEATHER STYLE',  // ← Change this
  style: TextStyle(...),
),
```

### Change Bank Account Info
Find in PaymentScreen bank transfer UI:
```dart
_bankRow('은행', '신한은행'),           // ← Change
_bankRow('계좌번호', '110-513-274839'), // ← Change
_bankRow('예금주', 'WeatherStyle'),     // ← Change
```

---

## Debugging Tips

### Image URLs Not Loading
1. Check that `_baseUrl` is correct in main.dart
2. Verify product.imageUrl is correct in database
3. Check backend is running and accessible
4. Look at errorBuilder placeholder (gray box with icon)

### Payment Screen Not Appearing
1. Check PaymentScreen is imported/included
2. Verify CartCheckoutScreen.Navigator.push() syntax
3. Check payMethod, totalAmount, cartItems parameters

### Success Screen Not Animating
1. Check AnimationController is initialized in initState
2. Verify _controller.forward() is called
3. Check SingleTickerProviderStateMixin is present

### Timeline Not Showing Correctly
1. Verify OrderStatus enum values are correct
2. Check step.done logic matches order.status.index
3. Verify _TrackingStep data is properly created
4. Check date formatting matches locale

### Navigation Stack Issues
1. Use Navigator.of(context).popUntil((route) => route.isFirst)
2. Don't use Navigator.pop() multiple times
3. Use pushReplacement() instead of push() for PaymentSuccessScreen

---

## Size & Performance

| Class | Lines | Dependencies | Heavy Operations |
|-------|-------|--------------|------------------|
| CartCheckoutScreen | ~350 | NumberFormat, Navigator | Image.network |
| PaymentScreen | ~800 | NumberFormat, Navigator, Form | Image rendering |
| PaymentSuccessScreen | ~220 | AnimationController | Scale/Fade animation |
| OrderDetailScreen | ~290 | NumberFormat, DateFormat | Image.network, Timeline |
| **Total** | **~1,700** | **Minimal** | **All async, optimized** |

---

## Next Steps After Integration

1. ✅ Add classes to main.dart
2. ✅ Connect navigation in CartScreen
3. ✅ Connect navigation in MyPage/OrderListScreen
4. ✅ Test all 4 screens work together
5. ✅ Test image loading with proxy URLs
6. ✅ Test form validation and payment flow
7. ✅ Handle real payment API integration
8. ✅ Add real order creation logic
9. ✅ Add database persistence
10. ✅ Deploy to production

---

## Version Info

- **Source**: weather_outfit_app2/lib/main.dart
- **Target**: weather_outfit_app/lib/main.dart
- **Extraction Date**: 2026-05-27
- **Classes**: 4 major + 1 helper (_TrackingStep)
- **Total Lines**: 1,700+
- **Adaptations**: Image URL proxy formatting, DeliveryAddressScreen placeholder
- **Status**: ✅ Ready for integration

---

## Support Resources

- **Detailed Docs**: See EXTRACTION_SUMMARY.md
- **Integration Help**: See INTEGRATION_GUIDE.md
- **Source Code**: weather_outfit_app2/lib/main.dart (lines 5267-7649)
- **Complete Code**: EXTRACTED_CLASSES.dart

---

## Last Checklist Before Pasting

- [ ] weather_outfit_app/lib/main.dart is open in editor
- [ ] You're at the very end of file (line 4420)
- [ ] Cursor is positioned before final closing brace `}`
- [ ] EXTRACTED_CLASSES.dart file is ready to copy
- [ ] Backup of main.dart is created
- [ ] You have all 4 classes needed
- [ ] No import statements are duplicated
- [ ] Models (Order, CartItem, Product, etc.) already exist in file

**Ready to paste? Copy all of EXTRACTED_CLASSES.dart and paste at the end of weather_outfit_app/lib/main.dart!**
