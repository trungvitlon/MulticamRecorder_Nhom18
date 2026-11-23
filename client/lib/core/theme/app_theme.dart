import 'package:flutter/material.dart';

class HustColors {
  static const Color canvas = Color(0xFF111318);       // Nền Studio tối
  static const Color surface = Color(0xFF181C24);      // Nền Card / Ô nhập
  static const Color border = Color(0xFF2A303C);       // Viền thép kỹ thuật
  static const Color hustRed = Color(0xFFAA1D22);      // Đỏ Bách Khoa chủ đạo
  static const Color hustRedDark = Color(0xFF821317);  // Đỏ HUST đậm
  static const Color recRed = Color(0xFFEF4444);       // Đỏ báo REC / Lỗi
  static const Color readyGreen = Color(0xFF10B981);   // Xanh sẵn sàng
  static const Color amber = Color(0xFFF59E0B);        // Vàng xử lý / Upload
  static const Color textPrimary = Color(0xFFF8FAFC);  // Trắng sáng
  static const Color textSecondary = Color(0xFF94A3B8);// Xám dịu
}

class AppTheme {
  static ThemeData get hustStudioTheme {
    final base = ThemeData.dark();
    return base.copyWith(
      scaffoldBackgroundColor: HustColors.canvas,
      primaryColor: HustColors.hustRed,
      colorScheme: const ColorScheme.dark(
        primary: HustColors.hustRed,
        secondary: HustColors.hustRedDark,
        surface: HustColors.surface,
        error: HustColors.recRed,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: HustColors.textPrimary,
        displayColor: HustColors.textPrimary,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: HustColors.surface,
        foregroundColor: HustColors.textPrimary,
        elevation: 0,
        centerTitle: true,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: HustColors.surface,
        hintStyle: const TextStyle(color: HustColors.textSecondary, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: HustColors.border, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: HustColors.hustRed, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: HustColors.recRed, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: HustColors.recRed, width: 1.8),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: HustColors.hustRed,
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.4),
          elevation: 0,
        ),
      ),
    );
  }
}