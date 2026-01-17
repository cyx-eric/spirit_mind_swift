import 'package:flutter/material.dart';
import 'package:blurry/blurry.dart';

class FlutterBlurDialog {
  static void showConfirm({
    required BuildContext context,
    required String title,
    required String content,
    required VoidCallback onConfirm,
    String confirmText = '确定',
    String cancelText = '取消',
  }) {
    Blurry.warning(
      title: title,
      description: content,
      confirmButtonText: confirmText,
      onConfirmButtonPressed: onConfirm,
      themeColor: Colors.red,
      titleTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      buttonTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      descriptionTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
    ).show(context);
  }

  static void showInfo({
    required BuildContext context,
    required String title,
    required String content,
    VoidCallback? onConfirm,
  }) {
    Blurry.info(
      title: title,
      description: content,
      confirmButtonText: '确定',
      onConfirmButtonPressed: onConfirm ?? () => Navigator.pop(context),
      themeColor: Colors.blue,
      titleTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      buttonTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      descriptionTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
    ).show(context);
  }

  static void showError({
    required BuildContext context,
    required String title,
    required String content,
  }) {
    Blurry.error(
      title: title,
      description: content,
      confirmButtonText: '关闭',
      onConfirmButtonPressed: () => Navigator.pop(context),
      themeColor: Colors.red,
      titleTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      buttonTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      descriptionTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
    ).show(context);
  }

  static void showSuccess({
    required BuildContext context,
    required String title,
    required String content,
  }) {
    Blurry.success(
      title: title,
      description: content,
      confirmButtonText: '确定',
      onConfirmButtonPressed: () => Navigator.pop(context),
      themeColor: Colors.green,
      titleTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      buttonTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
      descriptionTextStyle: const TextStyle(fontFamily: 'SF Pro Display', inherit: true),
    ).show(context);
  }
}
