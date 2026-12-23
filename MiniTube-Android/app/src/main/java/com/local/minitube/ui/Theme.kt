// SPDX-License-Identifier: GPL-3.0-only
package com.local.minitube.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val YtRed = Color(0xFFFF0033)

private val Light = lightColorScheme(
    primary = Color(0xFF0F0F0F), onPrimary = Color.White,
    secondary = YtRed, onSecondary = Color.White,
    tertiary = Color(0xFF065FD4),
    background = Color.White, surface = Color.White, onSurface = Color(0xFF0F0F0F),
    surfaceVariant = Color(0xFFF2F2F2), onSurfaceVariant = Color(0xFF606060),
    surfaceContainer = Color(0xFFF7F7F7), surfaceContainerHigh = Color(0xFFF0F0F0), surfaceContainerLow = Color.White,
    outlineVariant = Color(0xFFE5E5E5),
)
private val Dark = darkColorScheme(
    primary = Color(0xFFF1F1F1), onPrimary = Color(0xFF0F0F0F),
    secondary = YtRed, onSecondary = Color.White,
    tertiary = Color(0xFF3EA6FF),
    background = Color(0xFF0F0F0F), surface = Color(0xFF0F0F0F), onSurface = Color(0xFFF1F1F1),
    surfaceVariant = Color(0xFF272727), onSurfaceVariant = Color(0xFFAAAAAA),
    surfaceContainer = Color(0xFF1A1A1A), surfaceContainerHigh = Color(0xFF212121), surfaceContainerLow = Color(0xFF0F0F0F),
    outlineVariant = Color(0xFF303030),
)

/** theme: 0 system, 1 light, 2 dark */
@Composable
fun MiniTheme(theme: Int, content: @Composable () -> Unit) {
    val dark = when (theme) { 1 -> false; 2 -> true; else -> isSystemInDarkTheme() }
    MaterialTheme(colorScheme = if (dark) Dark else Light, content = content)
}

@Composable
fun isDark(): Boolean = MaterialTheme.colorScheme.background == Dark.background
