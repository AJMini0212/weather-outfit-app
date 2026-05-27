# Integration Guide for Extracted Classes

## Quick Copy-Paste Integration

### Step 1: Add the Classes
1. Open `C:\2\Weather\flutter\weather_outfit_app\lib\main.dart`
2. Go to the very end of the file (line 4420, just before the final `}`)
3. Paste the entire contents from `EXTRACTED_CLASSES.dart`
4. Save the file

### Step 2: Update Navigation Hooks

#### In Your Cart Screen (SearchTab or wherever checkout button is):
```dart
// Add this navigation call to your checkout button:
Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => CartCheckoutScreen(
      cartItems: _cartItems,  // Your cart items list
      onPlaceOrder: ({
        required String payMethod,
        required String deliveryMethod,
      }) {
        // Handle order placement here
        // This callback is called from PaymentSuccessScreen
        _placeOrder(payMethod: payMethod, deliveryMethod: deliveryMethod);
      },
    ),
  ),
);
```

#### In Your MyPage/OrderHistory Screen:
```dart
// Add this navigation call to order list items:
Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => OrderDetailScreen(order: order),
  ),
);
```

### Step 3: Update Your Order Model (if needed)

Ensure your `Order` class has these properties:
```dart
class Order {
  final String id;
  final DateTime orderedAt;
  final List<OrderItem> items;
  final int totalPrice;
  final int shippingFee;
  OrderStatus status;  // Must be mutable or provide status setter
  final String trackingNumber;
  final String payMethod;
  final String deliveryMethod;
  
  // Also add these getters if not present:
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
        return const Color(0xFFFFC107);
      case OrderStatus.shipping:
        return const Color(0xFF4CAF50);
      case OrderStatus.delivered:
        return const Color(0xFF757575);
    }
  }
}
```

---

## Class Dependencies & Flow

### User Flow
```
CartScreen
  ↓ (Click checkout)
CartCheckoutScreen
  ├─ Select delivery method
  ├─ Select payment method
  └─ Click "결제하기" button
      ↓
    PaymentScreen
      ├─ Fill payment details (varies by method)
      └─ Click "결제" button
          ↓ (1.8 second processing)
        PaymentSuccessScreen
          ├─ Show confirmation with order details
          └─ Click "주문 내역 확인하기"
              ↓
            OrderListScreen
              ↓ (Click order item)
            OrderDetailScreen
              ├─ Show shipping timeline
              ├─ Show order details
              ├─ Show product list
              └─ Show payment breakdown
```

---

## Key Configuration Points

### 1. Base URL for Image Proxy
The code uses the global `_baseUrl` constant:
```dart
const String _baseUrl = 'https://weatherstyle-backend-773203738037.asia-northeast3.run.app';
```
All product images are requested as: `'$_baseUrl${item.product.imageUrl}'`

**If you change your backend URL**, update this constant in main.dart.

### 2. Shipping Fee Calculation
Currently set in `CartCheckoutScreen._CartCheckoutScreenState.build()`:
```dart
final shipping = subtotal >= 50000 ? 0 : 3000;
```
- Free shipping for orders ≥ 50,000 won
- 3,000 won shipping for orders < 50,000 won

**To change**: Update line in CartCheckoutScreen

### 3. Payment Methods Available
In `CartCheckoutScreen._CartCheckoutScreenState`:
```dart
final List<String> _payMethods = ['신용카드', '카카오페이', '네이버페이', '무통장입금'];
```

**To add/remove methods**: Update this list and add corresponding UI builder in PaymentScreen

### 4. Bank Account Info (for 무통장입금)
In `PaymentScreen._PaymentScreenState._buildBankTransferUI()`:
```dart
_bankRow('은행', '신한은행'),
_bankRow('계좌번호', '110-513-274839'),
_bankRow('예금주', 'WeatherStyle'),
```

**To update**: Change these values in the bank transfer UI

### 5. Order ID Generation
In `PaymentSuccessScreen._PaymentSuccessScreenState.initState()`:
```dart
final String _orderId =
    'WS${DateTime.now().year}${DateTime.now().month.toString().padLeft(2, '0')}${DateTime.now().day.toString().padLeft(2, '0')}${DateTime.now().millisecondsSinceEpoch % 1000}';
```
Format: `WS` + YYYYMMDD + last 3 digits of milliseconds
Example: `WS202605271234`

**To change format**: Modify the string construction logic

### 6. Estimated Delivery Date
In `PaymentSuccessScreen._PaymentSuccessScreenState.build()`:
```dart
final estimatedDate = DateTime.now().add(const Duration(days: 3));
```
Currently set to 3 days after purchase.

**To change**: Update the Duration parameter

---

## Common Customizations

### Change Card Brand Name in Credit Card UI
In `PaymentScreen._PaymentScreenState._buildCreditCardUI()`:
```dart
const Text(
  'WEATHER STYLE',  // ← Change this
  style: TextStyle(
    color: Colors.white70,
    fontSize: 12,
    letterSpacing: 2,
  ),
),
```

### Change Kakao Pay Color
In `PaymentScreen._PaymentScreenState._buildKakaoPayUI()`:
```dart
Container(
  width: double.infinity,
  padding: const EdgeInsets.all(28),
  decoration: BoxDecoration(
    color: const Color(0xFFFEE500),  // ← Kakao yellow
    borderRadius: BorderRadius.circular(16),
  ),
```

### Change Naver Pay Color
In `PaymentScreen._PaymentScreenState._buildNaverPayUI()`:
```dart
Container(
  width: double.infinity,
  padding: const EdgeInsets.all(28),
  decoration: BoxDecoration(
    color: const Color(0xFF03C75A),  // ← Naver green
    borderRadius: BorderRadius.circular(16),
  ),
```

### Adjust Product Image Size in OrderDetailScreen
In `OrderDetailScreen.build()` - product image section:
```dart
Image.network(
  '$_baseUrl${item.product.imageUrl}',
  width: 72,    // ← Change width
  height: 72,   // ← Change height
  fit: BoxFit.cover,
  ...
)
```

### Change Timeline Colors
In `OrderDetailScreen` - timeline dot color:
```dart
Container(
  width: 24,
  height: 24,
  decoration: BoxDecoration(
    color: step.done ? Colors.black : Colors.grey[200],  // ← Customize colors
    shape: BoxShape.circle,
  ),
```

---

## Error Handling

### Image Loading Failures
All `Image.network()` widgets have `errorBuilder` that shows a gray placeholder:
```dart
errorBuilder: (_, _, _) => Container(
  width: 64,
  height: 64,
  color: Colors.grey[100],
  child: const Icon(
    Icons.image_not_supported_outlined,
    color: Colors.grey,
  ),
),
```

### Network Timeout
PaymentScreen simulates 1.8 second processing:
```dart
await Future.delayed(const Duration(milliseconds: 1800));
```

In production, replace this with actual payment API call.

### Form Validation
Credit card form uses GlobalKey<FormState> validation:
```dart
_formKey.currentState!.validate()
```

Validators check:
- Card number: Must be 16 digits
- Expiry: Must be MM/YY format
- CVC: Must be 3 digits
- Cardholder name: Must not be empty

---

## Production Considerations

### 1. Credit Card Information
Currently mock validation only. For production:
- Integrate with actual payment gateway (KG INICIS, NHN KCP, etc.)
- Use secure payment token instead of raw card data
- Never store card numbers in app

### 2. Payment Processing
Replace the 1.8 second delay:
```dart
await Future.delayed(const Duration(milliseconds: 1800));
```
with actual API call to your backend.

### 3. Order Confirmation
Update the `onPlaceOrder` callback to:
- Save order to database
- Send confirmation email
- Update inventory
- Generate receipt

### 4. Tracking Number
Currently mock value from Order model. In production:
- Integrate with shipping provider API
- Auto-generate or fetch real tracking number
- Update in real-time as shipping status changes

### 5. Image URLs
Ensure all product images are:
- Properly formatted with proxy URL
- Cached for performance
- Valid and accessible from user's network

---

## Testing Scenarios

### Test Case 1: Credit Card Payment
1. Add items to cart
2. Click checkout
3. Select "일반배송" and "신용카드"
4. Click "결제하기"
5. Fill credit card form:
   - Card: 1234 5678 9012 3456
   - Expiry: 12/25
   - CVC: 123
   - Name: TEST USER
6. Click "결제하기"
7. Verify success screen appears
8. Verify order details show correctly

### Test Case 2: Kakao Pay Payment
1. Repeat steps 1-4 above
2. Select "카카오페이" instead
3. Click "결제하기"
4. Verify Kakao Pay UI appears
5. Verify success screen appears

### Test Case 3: Order Detail View
1. Navigate to OrderListScreen (MyPage)
2. Click on an order
3. Verify timeline displays correctly based on OrderStatus
4. Verify tracking number appears if status >= shipping
5. Verify product images load
6. Verify pricing breakdown is correct

---

## File Locations Reference

| File | Purpose |
|------|---------|
| `EXTRACTED_CLASSES.dart` | Complete code to copy-paste |
| `EXTRACTION_SUMMARY.md` | Detailed class documentation |
| `INTEGRATION_GUIDE.md` | This file - integration instructions |
| `weather_outfit_app/lib/main.dart` | Target integration file |
| `weather_outfit_app2/lib/main.dart` | Source file (reference only) |

---

## Support for Issues

### Image Not Loading
- Check `_baseUrl` is correct
- Verify product.imageUrl is valid path on backend
- Check network connectivity in emulator/device
- Verify backend CORS is configured correctly

### Payment Processing Hangs
- Check 1.8 second delay is not too long
- Verify `_processPayment()` async function completes
- Check `Navigator.pushReplacement()` is called properly

### Order Details Not Showing
- Verify Order model has all required properties
- Check OrderStatus enum values match expectations
- Verify _TrackingStep is properly instantiated
- Check date formatting matches locale

### Navigation Issues
- Ensure MaterialApp is wrapping all screens
- Verify route names/parameters match
- Check Navigator context is correct
- Use Navigator.of(context) for consistency
