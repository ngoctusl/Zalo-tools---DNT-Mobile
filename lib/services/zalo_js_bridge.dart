import 'dart:convert';

class ZaloJsBridge {
  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

  /// Chạy ngay AT_DOCUMENT_START: chỉ ẩn trạng thái focus (KHÔNG ép document.hidden=true
  /// để tránh kích hoạt hộp thoại "Nhấn kích hoạt để sử dụng trên Tab này" của Zalo Web).
  static const String keepPhoneNotifStartScript = r'''
(function() {
  if (window.__zaloPhoneNotifGuardInstalled) return;
  window.__zaloPhoneNotifGuardInstalled = true;
  window.__zaloWatchAllowFocus = false;

  try {
    var origHasFocus = document.hasFocus ? document.hasFocus.bind(document) : function() { return false; };
    document.hasFocus = function() {
      return window.__zaloWatchAllowFocus ? origHasFocus() : false;
    };
  } catch (e) {}
})();
''';

  static const String initScript = r'''
(function() {
  if (window.__zaloWatchInjected) return;
  window.__zaloWatchInjected = true;

  function postToFlutter(payload) {
    try {
      var serialized = JSON.stringify(payload);
      if (window.flutter_inappwebview && typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('ZaloBridge', serialized);
      } else if (window.ZaloBridge && typeof window.ZaloBridge.postMessage === 'function') {
        window.ZaloBridge.postMessage(serialized);
      }
    } catch (e) {}
  }

  function normalizeTitle(str) {
    return (str || '').replace(/\u00A0/g, ' ').replace(/\s+/g, ' ').trim();
  }

  function simpleHash(str) {
    var h = 2166136261;
    for (var i = 0; i < str.length; i++) {
      h ^= str.charCodeAt(i);
      h += (h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24);
    }
    return (h >>> 0).toString(36);
  }

  function extractTimeHHMM(raw) {
    var m = (raw || '').match(/\b([01]?\d|2[0-3]):[0-5]\d\b/);
    return m ? m[0] : '';
  }

  function isNoiseFileName(name) {
    var lower = (name || '').trim().toLowerCase();
    if (!lower) return true;
    var bad = [
      'lưu về máy', 'tải về', 'tải xuống', 'tải về để xem lâu dài',
      'xem', 'mở', 'chia sẻ', 'chuyển tiếp', 'hd', 'file', 'attachment'
    ];
    if (bad.indexOf(lower) !== -1) return true;
    if (/^\d+(?:[.,]\d+)?\s*(b|kb|mb|gb|tb)$/i.test(lower)) return true;
    if (/^\d{1,2}:\d{2}$/.test(lower)) return true;
    return false;
  }

  function extractSenderUidFromNode(node) {
    try {
      var scope = node ? (node.closest('.chat-item') || node) : null;
      if (!scope) return '';
      var avaImg = scope.querySelector('img[data-ava-uid], [data-ava-uid]');
      if (avaImg) {
        var uid = (avaImg.getAttribute('data-ava-uid') || '').trim();
        if (uid) return uid;
      }
    } catch (e) {}
    return '';
  }

  function detectAdminRole(node, activeGroupId) {
    if (!node) return { isAdmin: false, role: '' };
    try {
      var scope = node.closest('.chat-item') || node;
      var senderUid = extractSenderUidFromNode(scope);
      if (activeGroupId && senderUid) {
        var mgrs = getZaloWebpackManagers();
        var gm = mgrs && mgrs.groupMgr;
        if (gm) {
          try {
            if (typeof gm.isGroupOwner === 'function' && gm.isGroupOwner(activeGroupId, senderUid)) {
              return { isAdmin: true, role: 'Trưởng nhóm' };
            }
            if (typeof gm.getGroupOwnerId === 'function' && String(gm.getGroupOwnerId(activeGroupId) || '') === senderUid) {
              return { isAdmin: true, role: 'Trưởng nhóm' };
            }
            if (typeof gm.isGroupAdmin === 'function' && gm.isGroupAdmin(activeGroupId, senderUid)) {
              return { isAdmin: true, role: 'Phó nhóm' };
            }
          } catch (e) {}
        }
      }
      var keyEl = scope.querySelector(
        '.fa-key, [class*="key-icon"], [class*="key_icon"], [class*="admin-key"], [class*="leader"], [class*="deputy"], [class*="owner"], [data-id*="Key"], [title*="Trưởng nhóm"], [title*="Phó nhóm"], [aria-label*="Trưởng nhóm"], [aria-label*="Phó nhóm"]'
      );
      if (keyEl) {
        var label = ((keyEl.getAttribute('title') || '') + ' ' + (keyEl.getAttribute('aria-label') || '') + ' ' + (keyEl.className || '')).toLowerCase();
        if (label.indexOf('phó') !== -1 || label.indexOf('deputy') !== -1 || label.indexOf('silver') !== -1) {
          return { isAdmin: true, role: 'Phó nhóm' };
        }
        return { isAdmin: true, role: 'Trưởng nhóm' };
      }
      var avatarBadge = scope.querySelector('.zavatar-container [class*="badge"], .chat-avatar [class*="icon"], .zavatar-container svg');
      if (avatarBadge) {
        var cls = (avatarBadge.className && avatarBadge.className.toString ? avatarBadge.className.toString() : '').toLowerCase();
        if (cls.indexOf('key') !== -1 || cls.indexOf('admin') !== -1 || cls.indexOf('gold') !== -1 || cls.indexOf('silver') !== -1) {
          return { isAdmin: true, role: cls.indexOf('silver') !== -1 ? 'Phó nhóm' : 'Trưởng nhóm' };
        }
      }
    } catch (e) {}
    return { isAdmin: false, role: '' };
  }

  function extractCleanNodeText(node, senderName) {
    if (!node) return '';
    try {
      var clone = node.cloneNode(true);
      var removeSelectors = [
        '.message-sender-name',
        '.chat-sender',
        '[class*="sender-name"]',
        '.card-send-time',
        '.card-send-time__sendTime',
        '.chat-time',
        '[class*="sendTime"]',
        '[class*="reaction"]',
        '[class*="emoji-list"]',
        '[class*="msg-action"]',
        '[class*="message-action"]',
        '[class*="file-message__actions"]',
        '[class*="card-file__actions"]',
        'button'
      ];
      removeSelectors.forEach(function(sel) {
        clone.querySelectorAll(sel).forEach(function(el) {
          if (el && el.parentNode) el.parentNode.removeChild(el);
        });
      });

      var raw = (clone.innerText || clone.textContent || '').trim();
      raw = raw.replace(/\/-[a-zA-Z0-9_]+/g, ' ');
      raw = raw.replace(/(^|\s)(:>|:[oO]|:-?\(\(|:-?[hH]|:\)\)|:-\(|:-\)|;-\))(?=\s|$)/g, ' ');

      var noiseLines = {
        'tải về để xem lâu dài': true,
        'lưu về máy': true,
        'tải về': true,
        'tải xuống': true,
        'chuyển tiếp': true,
        'trả lời': true,
        'thu hồi': true,
        'đã xem': true,
        'đã nhận': true,
        'đã gửi': true,
        'đang gửi': true,
        'xem thêm': true,
        'hd': true
      };

      var senderLower = (senderName || '').trim().toLowerCase();
      var lines = raw.split(/\r?\n/);
      var out = [];
      var skippedSender = false;
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].replace(/\s+/g, ' ').trim();
        if (!line) continue;
        var lower = line.toLowerCase();
        if (!skippedSender && senderLower && lower === senderLower) {
          skippedSender = true;
          continue;
        }
        if (noiseLines[lower]) continue;
        if (/^\d+(?:[.,]\d+)?\s*(b|kb|mb|gb|tb)$/i.test(lower)) continue;
        if (/^\d{1,2}:\d{2}(\s*(hôm qua|hôm nay|am|pm))?$/i.test(lower)) continue;
        out.push(line);
      }
      return out.join('\n').trim();
    } catch (e) {
      return '';
    }
  }

  function extractConversationTitle(el) {
    if (!el) return '';
    var titleEl = el.querySelector(
      '.conv-item-title__name, [data-id="lbl_Conv_Name"], .conv-name, .conv-item-title .truncate, [class*="conv-name"], [class*="search-item__name"], [class*="contact-item__name"], [class*="item-title"], span[title]'
    );
    if (titleEl) {
      var direct = normalizeTitle(titleEl.getAttribute('title') || titleEl.innerText || titleEl.textContent || '');
      if (direct) return direct;
    }
    var fallback = el.querySelector('.truncate, [class*="title"], [class*="name"]');
    if (fallback) {
      var fb = normalizeTitle(fallback.getAttribute('title') || fallback.innerText || fallback.textContent || '');
      if (fb) return fb;
    }
    var rawLines = (el.innerText || el.textContent || '').split(/\r?\n/).map(normalizeTitle).filter(Boolean);
    return rawLines.length > 0 ? rawLines[0] : '';
  }

  function getActiveChatFullName() {
    var headerEl = document.querySelector(
      '[data-id="lbl_ChatHeader_Title"], .header-title-text, #header .header-title, .chat-header-title, .header__title, header .truncate'
    );
    var headerTitle = headerEl
      ? normalizeTitle(headerEl.getAttribute('title') || headerEl.innerText || headerEl.textContent || '')
      : '';

    var selectedConv = document.querySelector(
      '.conv-item.selected, .conv-item[class*="selected"], .conv-item[class*="active"], [data-id^="div_Tab_"].selected'
    );
    var selectedTitle = selectedConv ? extractConversationTitle(selectedConv) : '';

    if (selectedTitle) {
      if (!headerTitle) return selectedTitle;
      var hClean = headerTitle.replace(/\.{2,}$|…$/, '').trim().toLowerCase();
      if (selectedTitle.toLowerCase().indexOf(hClean) === 0 || selectedTitle.length > headerTitle.length) {
        return selectedTitle;
      }
    }
    return headerTitle;
  }

  function setNativeInputValue(inputEl, val) {
    var proto = window.HTMLInputElement && window.HTMLInputElement.prototype;
    var setter = proto && Object.getOwnPropertyDescriptor(proto, 'value') && Object.getOwnPropertyDescriptor(proto, 'value').set;
    if (setter) {
      setter.call(inputEl, val);
    } else {
      inputEl.value = val;
    }
    inputEl.dispatchEvent(new Event('input', { bubbles: true }));
    inputEl.dispatchEvent(new Event('change', { bubbles: true }));
    inputEl.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true, key: 'a' }));
  }


  var lastAutoActivateTs = 0;
  function tryAutoClickActivateDialog() {
    try {
      var now = Date.now();
      if (now - lastAutoActivateTs < 2500) return false;
      var dialogs = document.querySelectorAll(
        '.zl-modal__dialog, .modal-dialog, [role="dialog"], .z-modal, .zl-modal'
      );
      for (var i = 0; i < dialogs.length; i++) {
        var dlg = dialogs[i];
        var txt = (dlg.innerText || dlg.textContent || '').toLowerCase();
        if (txt.indexOf('kích hoạt') !== -1 && (txt.indexOf('tab') !== -1 || txt.indexOf('mở zalo') !== -1)) {
          var btns = dlg.querySelectorAll('button, .z--btn--fill--primary, [role="button"], a');
          for (var j = 0; j < btns.length; j++) {
            var bTxt = (btns[j].innerText || btns[j].textContent || '').trim().toLowerCase();
            if (bTxt === 'kích hoạt' || bTxt.indexOf('kích hoạt') !== -1) {
              lastAutoActivateTs = now;
              window.__zaloWatchAllowFocus = true;
              btns[j].click();
              setTimeout(function() {
                window.__zaloWatchAllowFocus = false;
                window.__zaloWatchScanConversations();
                window.__zaloWatchScanActiveChat();
              }, 1400);
              return true;
            }
          }
        }
      }
      // Fallback: tìm nút "Kích hoạt" trực tiếp nếu cấu trúc modal thay đổi
      var allBtns = document.querySelectorAll('button, [role="button"], .z--btn--fill--primary');
      for (var k = 0; k < allBtns.length; k++) {
        var btn = allBtns[k];
        var label = (btn.innerText || btn.textContent || '').trim().toLowerCase();
        if (label === 'kích hoạt') {
          var parentTxt = (btn.parentElement && btn.parentElement.parentElement ? (btn.parentElement.parentElement.innerText || '') : '').toLowerCase();
          if (parentTxt.indexOf('tab') !== -1 || parentTxt.indexOf('sử dụng') !== -1) {
            lastAutoActivateTs = now;
            window.__zaloWatchAllowFocus = true;
            btn.click();
            setTimeout(function() {
              window.__zaloWatchAllowFocus = false;
              window.__zaloWatchScanConversations();
              window.__zaloWatchScanActiveChat();
            }, 1400);
            return true;
          }
        }
      }
    } catch (e) {}
    return false;
  }


  function normalizeImgSrc(raw) {
    var s = (raw || '').trim();
    if (!s) return '';
    if (s.indexOf('//') === 0) return 'https:' + s;
    if (s.indexOf('http://') === 0 || s.indexOf('https://') === 0 || s.indexOf('data:image/') === 0) {
      return s;
    }
    return '';
  }

  function canvasToSmallDataUrl(sourceEl) {
    try {
      var c = document.createElement('canvas');
      c.width = 96;
      c.height = 96;
      var ctx = c.getContext('2d');
      ctx.drawImage(sourceEl, 0, 0, 96, 96);
      return c.toDataURL('image/jpeg', 0.82);
    } catch (e) {
      return '';
    }
  }

  function extractAvatarUrl(el) {
    try {
      if (!el) return '';
      var avatarWrap = el.querySelector('.zavatar-container, .zavatar, [class*="zavatar"], [class*="avatar"], [data-id*="Ava"]') || el;
      var imgs = avatarWrap.querySelectorAll('img');
      for (var i = 0; i < imgs.length; i++) {
        var img = imgs[i];
        var raw = (img.currentSrc || img.src || img.getAttribute('src') || img.getAttribute('data-src') || '').trim();
        if (!raw && img.getAttribute('srcset')) {
          raw = img.getAttribute('srcset').split(',')[0].trim().split(/\s+/)[0];
        }
        var norm = normalizeImgSrc(raw);
        if (norm) {
          if (norm.indexOf('.svg') !== -1 && imgs.length > 1) continue;
          return norm;
        }
        if (raw.indexOf('blob:') === 0 && img.complete && img.naturalWidth > 0) {
          var dataUrl = canvasToSmallDataUrl(img);
          if (dataUrl) return dataUrl;
        }
      }
      var canvases = avatarWrap.querySelectorAll('canvas');
      for (var cIdx = 0; cIdx < canvases.length; cIdx++) {
        var cv = canvases[cIdx];
        if (cv.width > 0 && cv.height > 0) {
          var cvData = canvasToSmallDataUrl(cv);
          if (cvData) return cvData;
        }
      }
      var bgNodes = avatarWrap.querySelectorAll('[style*="background"], .zavatar-img, .a-child, .rel, div, span');
      var maxScan = Math.min(bgNodes.length, 24);
      for (var j = 0; j < maxScan; j++) {
        var bg = window.getComputedStyle(bgNodes[j]).backgroundImage || bgNodes[j].style.backgroundImage || '';
        if (!bg || bg === 'none') continue;
        var m = bg.match(/url\(["']?((?:https?:)?\/\/[^"')]+|data:image\/[^"')]+)["']?\)/i);
        if (m && m[1]) {
          var bn = normalizeImgSrc(m[1]);
          if (bn) return bn;
        }
      }
      var selfBg = window.getComputedStyle(avatarWrap).backgroundImage || '';
      var m2 = selfBg.match(/url\(["']?((?:https?:)?\/\/[^"')]+|data:image\/[^"')]+)["']?\)/i);
      if (m2 && m2[1]) {
        var sn = normalizeImgSrc(m2[1]);
        if (sn) return sn;
      }
    } catch (e) {}
    return '';
  }


  function isAvatarUrlExpired(url) {
    try {
      if (!url || url.indexOf('http') !== 0) return false;
      var m = url.match(/[?&]time=(\d{9,11})\b/);
      if (!m) return false;
      var expSec = parseInt(m[1], 10);
      if (!expSec || isNaN(expSec)) return false;
      return expSec < Math.floor(Date.now() / 1000) - 30;
    } catch (e) {
      return false;
    }
  }

  function getZaloWebpackManagers() {
    try {
      if (window.__zaloWatchWpManagers && window.__zaloWatchWpManagers.friendMgr) {
        return window.__zaloWatchWpManagers;
      }
      if (!window.webpackJsonp || typeof window.webpackJsonp.push !== 'function') {
        return null;
      }
      var req = null;
      var mid = '__zw_' + Date.now() + '_' + Math.floor(Math.random() * 1000);
      var modMap = {};
      modMap[mid] = function(m, e, r) { req = r; };
      window.webpackJsonp.push([[mid], modMap, [[mid]]]);
      if (!req || !req.c) return null;
      var mods = Object.keys(req.c).map(function(k) {
        var m = req.c[k];
        return (m && m.exports && (m.exports.default || m.exports)) || null;
      }).filter(Boolean);
      var friendMgr = mods.find(function(x) {
        return typeof x.getFriendsSync === 'function' && typeof x.getAvatar === 'function';
      }) || null;
      var groupMgr = mods.find(function(x) {
        return typeof x.getGroupsListSync === 'function' && typeof x.getAvatarGroup === 'function';
      }) || null;
      var convMgr = mods.find(function(x) {
        return typeof x.getConversations === 'function' && typeof x.getConversation === 'function';
      }) || null;
      if (friendMgr || groupMgr || convMgr) {
        window.__zaloWatchWpManagers = {
          friendMgr: friendMgr,
          groupMgr: groupMgr,
          convMgr: convMgr
        };
        return window.__zaloWatchWpManagers;
      }
    } catch (e) {}
    return null;
  }

  function pickMemberAvatarsForGroup(g, friendMgr, friendAvatarById) {
    var urls = [];
    var seenUrl = {};
    function addUrl(raw) {
      var u = normalizeImgSrc(raw || '');
      if (!u || isAvatarUrlExpired(u) || seenUrl[u]) return;
      seenUrl[u] = true;
      urls.push(u);
    }
    try {
      var candidateIds = [];
      if (Array.isArray(g.memberIds)) {
        for (var i = 0; i < g.memberIds.length && candidateIds.length < 10; i++) {
          if (g.memberIds[i]) candidateIds.push(String(g.memberIds[i]));
        }
      }
      if (typeof g.topMember === 'string' && g.topMember.length > 0) {
        try {
          var parsed = JSON.parse(g.topMember);
          if (Array.isArray(parsed)) {
            for (var j = 0; j < parsed.length && candidateIds.length < 12; j++) {
              var it = parsed[j];
              if (it && typeof it === 'object') {
                addUrl(it.avatar || it.avt || '');
                if (it.id || it.uid || it.userId) candidateIds.push(String(it.id || it.uid || it.userId));
              } else if (it) {
                candidateIds.push(String(it));
              }
            }
          }
        } catch (e) {}
      } else if (Array.isArray(g.topMember)) {
        for (var k = 0; k < g.topMember.length && candidateIds.length < 12; k++) {
          var tm = g.topMember[k];
          if (tm && typeof tm === 'object') {
            addUrl(tm.avatar || tm.avt || '');
            if (tm.id || tm.uid || tm.userId) candidateIds.push(String(tm.id || tm.uid || tm.userId));
          } else if (tm) {
            candidateIds.push(String(tm));
          }
        }
      }
      if (g.creatorId) candidateIds.push(String(g.creatorId));
      for (var c = 0; c < candidateIds.length && urls.length < 4; c++) {
        var uid = candidateIds[c];
        if (friendAvatarById[uid]) addUrl(friendAvatarById[uid]);
        if (urls.length < 4 && friendMgr && typeof friendMgr.getAvatar === 'function') {
          try { addUrl(friendMgr.getAvatar(uid)); } catch (e) {}
        }
      }
    } catch (e) {}
    return urls.slice(0, 4);
  }

  async function extractMemoryCatalog() {
    var byName = {};
    var byId = {};
    var items = [];
    var convMetaById = {};
    try {
      var mgrs = getZaloWebpackManagers();
      if (!mgrs) return { byName: byName, byId: byId, items: items };
      var friendMgr = mgrs.friendMgr;
      var groupMgr = mgrs.groupMgr;
      var convMgr = mgrs.convMgr;
      var friendAvatarById = {};

      if (convMgr && typeof convMgr.getConversations === 'function') {
        try {
          var rawConvs = await convMgr.getConversations();
          var cArr = Array.isArray(rawConvs) ? rawConvs : Object.keys(rawConvs || {}).map(function(k) { return rawConvs[k]; });
          for (var ci = 0; ci < cArr.length; ci++) {
            var cv = cArr[ci];
            if (!cv || typeof cv !== 'object') continue;
            var cid = String(cv.userId || cv.id || cv.convId || '');
            if (!cid) continue;
            var unreadNum = parseInt(cv.unreadCount || cv.unread || cv.numUnread || 0, 10) || 0;
            var pinnedFlag = !!(cv.pinned && cv.pinned > 0) || !!cv.isPinned;
            convMetaById[cid] = {
              isGroup: !!cv.isGroup,
              unreadCount: unreadNum,
              isPinned: pinnedFlag,
              displayName: normalizeTitle(cv.displayName || cv.zaloName || cv.username || ''),
              zaloName: normalizeTitle(cv.zaloName || ''),
              avatar: normalizeImgSrc(cv.avatar || '')
            };
          }
        } catch (e) {}
      }

      if (friendMgr && typeof friendMgr.getFriendsSync === 'function') {
        var rawFriends = friendMgr.getFriendsSync() || [];
        var fArr = Array.isArray(rawFriends) ? rawFriends : Object.keys(rawFriends).map(function(k) { return rawFriends[k]; });
        for (var i = 0; i < fArr.length; i++) {
          var f = fArr[i];
          if (!f || typeof f !== 'object') continue;
          var uid = String(f.userId || f.uid || f.id || '');
          var dName = normalizeTitle(f.displayName || f.zaloName || f.username || '');
          var zName = normalizeTitle(f.zaloName || '');
          var alias = (zName && zName.toLowerCase() !== dName.toLowerCase()) ? zName : '';
          var ava = normalizeImgSrc(f.avatar || f.avt || '');
          if ((!ava || isAvatarUrlExpired(ava)) && uid && typeof friendMgr.getAvatar === 'function') {
            try {
              var freshAva = normalizeImgSrc(friendMgr.getAvatar(uid) || '');
              if (freshAva && !isAvatarUrlExpired(freshAva)) ava = freshAva;
            } catch (e) {}
          }
          if (uid && ava) friendAvatarById[uid] = ava;
          if (!dName || !isValidConversationName(dName, '')) continue;
          var cm = convMetaById[uid] || {};
          var info = {
            zaloId: uid,
            name: dName,
            aliasName: alias,
            avatarUrl: ava,
            avatarUrls: [],
            memberCount: 0,
            isPinned: !!cm.isPinned,
            unreadCount: cm.unreadCount || 0,
            isGroup: false,
            isGroupAccurate: true
          };
          if (uid) byId[uid] = info;
          byName[dName.toLowerCase()] = info;
          if (alias && !byName[alias.toLowerCase()]) {
            byName[alias.toLowerCase()] = info;
          }
          items.push({
            id: dName,
            zaloId: uid,
            name: dName,
            aliasName: alias,
            avatarUrl: ava,
            avatarUrls: [],
            memberCount: 0,
            isPinned: !!cm.isPinned,
            isGroup: false,
            isGroupAccurate: true,
            fromCatalog: true,
            lastMessagePreview: '',
            unreadCount: cm.unreadCount || 0
          });
        }
      }

      if (groupMgr && typeof groupMgr.getGroupsListSync === 'function') {
        var rawGroups = groupMgr.getGroupsListSync() || [];
        var gArr = Array.isArray(rawGroups) ? rawGroups : Object.keys(rawGroups).map(function(k) { return rawGroups[k]; });
        for (var j = 0; j < gArr.length; j++) {
          var g = gArr[j];
          if (!g || typeof g !== 'object') continue;
          var gid = String(g.userId || g.groupId || g.id || '');
          var gName = normalizeTitle(g.displayName || g.name || '');
          if (!gName || !isValidConversationName(gName, '')) continue;
          var gAva = normalizeImgSrc(g.avatar || g.avt || g.defaultAvatar || '');
          if ((!gAva || isAvatarUrlExpired(gAva)) && gid && typeof groupMgr.getAvatarGroup === 'function') {
            try {
              var freshGAva = normalizeImgSrc(groupMgr.getAvatarGroup(gid) || '');
              if (freshGAva && !isAvatarUrlExpired(freshGAva)) gAva = freshGAva;
            } catch (e) {}
          }
          var gAvaList = [];
          if (!gAva || isAvatarUrlExpired(gAva)) {
            gAva = '';
            gAvaList = pickMemberAvatarsForGroup(g, friendMgr, friendAvatarById);
            if (gAvaList.length === 1) {
              gAva = gAvaList[0];
              gAvaList = [];
            }
          }
          var gMemSet = {};
          var gMemberIds = [];
          function addMemId(rawId) {
            if (!rawId) return;
            var s = String(rawId).split('_')[0].trim();
            if (!s || s === '0' || gMemSet[s] || gMemberIds.length >= 500) return;
            gMemSet[s] = true;
            gMemberIds.push(s);
          }
          if (Array.isArray(g.memberIds)) { for (var mi = 0; mi < g.memberIds.length; mi++) addMemId(g.memberIds[mi]); }
          if (Array.isArray(g.memVerList)) { for (var mv = 0; mv < g.memVerList.length; mv++) addMemId(g.memVerList[mv]); }
          if (Array.isArray(g.adminIds)) { for (var ai = 0; ai < g.adminIds.length; ai++) addMemId(g.adminIds[ai]); }
          if (g.creatorId) addMemId(g.creatorId);
          var memCnt = parseInt(g.totalMember || gMemberIds.length || 0, 10) || 0;
          var gcm = convMetaById[gid] || {};
          var gInfo = {
            zaloId: gid,
            name: gName,
            aliasName: '',
            avatarUrl: gAva,
            avatarUrls: gAvaList,
            memberCount: memCnt,
            memberIds: gMemberIds,
            isPinned: !!gcm.isPinned,
            unreadCount: gcm.unreadCount || 0,
            isGroup: true,
            isGroupAccurate: true
          };
          if (gid) byId[gid] = gInfo;
          byName[gName.toLowerCase()] = gInfo;
          items.push({
            id: gName,
            zaloId: gid,
            name: gName,
            aliasName: '',
            avatarUrl: gAva,
            avatarUrls: gAvaList,
            memberCount: memCnt,
            memberIds: gMemberIds,
            isPinned: !!gcm.isPinned,
            isGroup: true,
            isGroupAccurate: true,
            fromCatalog: true,
            lastMessagePreview: '',
            unreadCount: gcm.unreadCount || 0
          });
        }
      }

      // Bổ sung người chưa kết bạn (noneFriends) từng có hội thoại trong convMgr
      var unknownUids = Object.keys(convMetaById).filter(function(cid) {
        return !byId[cid] && !convMetaById[cid].isGroup;
      });
      if (unknownUids.length > 0 && friendMgr) {
        var extraProfiles = [];
        try {
          if (typeof friendMgr.getProfileFriendsSync === 'function') {
            var resP = friendMgr.getProfileFriendsSync(unknownUids) || [];
            extraProfiles = Array.isArray(resP) ? resP : Object.keys(resP).map(function(k) { return resP[k]; });
          }
        } catch (e) {}
        var resolvedMap = {};
        for (var ep = 0; ep < extraProfiles.length; ep++) {
          var prof = extraProfiles[ep];
          if (prof && typeof prof === 'object') {
            var pUid = String(prof.userId || prof.uid || prof.id || '');
            if (pUid) resolvedMap[pUid] = prof;
          }
        }
        for (var uIdx = 0; uIdx < unknownUids.length; uIdx++) {
          var nUid = unknownUids[uIdx];
          var nf = resolvedMap[nUid] || null;
          if (!nf && typeof friendMgr.getProfileFriendByIdSync === 'function') {
            try { nf = friendMgr.getProfileFriendByIdSync(nUid); } catch (e) {}
          }
          var ncmPre = convMetaById[nUid] || {};
          var nfName = normalizeTitle(
            ncmPre.displayName ||
            (nf && (nf.displayName || nf.zaloName || nf.username)) ||
            (typeof friendMgr.getDName === 'function' ? friendMgr.getDName(nUid) : '') || ''
          );
          if (!nfName || !isValidConversationName(nfName, '')) continue;
          var nfZName = normalizeTitle((nf && nf.zaloName) || '');
          var nfAlias = (nfZName && nfZName.toLowerCase() !== nfName.toLowerCase()) ? nfZName : '';
          var nfAva = normalizeImgSrc(ncmPre.avatar || (nf && (nf.avatar || nf.avt)) || '');
          if ((!nfAva || isAvatarUrlExpired(nfAva)) && typeof friendMgr.getAvatar === 'function') {
            try {
              var freshNfAva = normalizeImgSrc(friendMgr.getAvatar(nUid) || '');
              if (freshNfAva && !isAvatarUrlExpired(freshNfAva)) nfAva = freshNfAva;
            } catch (e) {}
          }
          var ncm = convMetaById[nUid] || {};
          var nfInfo = {
            zaloId: nUid,
            name: nfName,
            aliasName: nfAlias,
            avatarUrl: nfAva,
            avatarUrls: [],
            memberCount: 0,
            isPinned: !!ncm.isPinned,
            unreadCount: ncm.unreadCount || 0,
            isGroup: false,
            isGroupAccurate: true
          };
          byId[nUid] = nfInfo;
          if (!byName[nfName.toLowerCase()]) byName[nfName.toLowerCase()] = nfInfo;
          items.push({
            id: nfName,
            zaloId: nUid,
            name: nfName,
            aliasName: nfAlias,
            avatarUrl: nfAva,
            avatarUrls: [],
            memberCount: 0,
            isPinned: !!ncm.isPinned,
            isGroup: false,
            isGroupAccurate: true,
            fromCatalog: true,
            lastMessagePreview: '',
            unreadCount: ncm.unreadCount || 0
          });
        }
      }
    } catch (e) {}
    return { byName: byName, byId: byId, items: items };
  }

  window.__zaloWatchRefreshAvatarById = function(zaloId, isGroup, targetName) {
    try {
      var mgrs = getZaloWebpackManagers();
      if (!mgrs) return false;
      var friendMgr = mgrs.friendMgr;
      var groupMgr = mgrs.groupMgr;
      var freshUrl = '';
      var freshUrls = [];
      if (isGroup && groupMgr && zaloId) {
        if (typeof groupMgr.getAvatarGroup === 'function') {
          var ga = normalizeImgSrc(groupMgr.getAvatarGroup(zaloId) || '');
          if (ga && !isAvatarUrlExpired(ga)) freshUrl = ga;
        }
        if (!freshUrl && typeof groupMgr.getGroupByIdSync === 'function') {
          var gObj = groupMgr.getGroupByIdSync(zaloId);
          if (gObj) {
            var ga2 = normalizeImgSrc(gObj.avatar || gObj.avt || '');
            if (ga2 && !isAvatarUrlExpired(ga2)) {
              freshUrl = ga2;
            } else {
              freshUrls = pickMemberAvatarsForGroup(gObj, friendMgr, {});
              if (freshUrls.length === 1) {
                freshUrl = freshUrls[0];
                freshUrls = [];
              }
            }
          }
        }
      } else if (friendMgr && zaloId) {
        if (typeof friendMgr.getAvatar === 'function') {
          var fa = normalizeImgSrc(friendMgr.getAvatar(zaloId) || '');
          if (fa && !isAvatarUrlExpired(fa)) freshUrl = fa;
        }
      }
      if (freshUrl || freshUrls.length > 0) {
        postToFlutter({
          type: 'avatar_refreshed',
          zaloId: zaloId || '',
          targetName: targetName || '',
          avatarUrl: freshUrl,
          avatarUrls: freshUrls
        });
        return true;
      }
    } catch (e) {}
    return false;
  };

  window.__zaloWatchLastCatalogPushTs = 0;

  window.__zaloWatchScrollAndScanConversations = async function() {
    try {
      window.__zaloWatchLastCatalogPushTs = 0;
      window.__zaloWatchScanConversations(true);
      var scroller = document.querySelector('#conversationListId .virtualized-scroll, #conversationListId [style*="overflow"], #conversationListId');
      if (!scroller || scroller.scrollHeight <= scroller.clientHeight + 80) return true;
      var origTop = scroller.scrollTop;
      var step = Math.max(360, Math.floor(scroller.clientHeight * 0.85));
      for (var s = 1; s <= 5; s++) {
        var nextTop = Math.min(scroller.scrollHeight, origTop + step * s);
        scroller.scrollTop = nextTop;
        await new Promise(function(r) { setTimeout(r, 260); });
        window.__zaloWatchScanConversations(false);
        if (nextTop + scroller.clientHeight >= scroller.scrollHeight - 20) break;
      }
      scroller.scrollTop = origTop;
      return true;
    } catch (e) {
      return false;
    }
  };

  function isValidConversationName(name, preview) {
    if (!name) return false;
    var n = name.trim();
    if (n.length < 2 || n.length > 120) return false;
    if (/:$/.test(n)) return false;
    var low = n.toLowerCase();
    if (low.indexOf('bạn:') === 0 || low.indexOf('tôi:') === 0) return false;
    if (/^\d{1,2}:\d{2}$/.test(n)) return false;
    if (/^\d+\s*(phút|giờ|ngày|tuần|giây)$/i.test(n)) return false;
    if (preview && n.toLowerCase() === preview.trim().toLowerCase() && n.indexOf(':') !== -1) return false;
    if (n.indexOf(': ') !== -1 && (/\.{2,}$|…$/.test(n) || /\.(pdf|docx?|xlsx?|pptx?|jpg|jpeg|png|webp|zip|rar)\b/i.test(n))) return false;
    return true;
  }

  function formatHHMMFromMs(ms) {
    try {
      var n = Number(ms);
      if (!n || isNaN(n)) return '';
      if (n < 100000000000) n = n * 1000;
      var dt = new Date(n);
      var hh = String(dt.getHours()).padStart(2, '0');
      var mm = String(dt.getMinutes()).padStart(2, '0');
      return hh + ':' + mm;
    } catch (e) {
      return '';
    }
  }

  function isLikelyZaloPhotoAttachment(href, msgType) {
    if (!href || href.indexOf('http') !== 0) return false;
    var mt = String(msgType || '').toLowerCase();
    if (mt && (mt.indexOf('video') >= 0 || mt.indexOf('voice') >= 0 ||
        mt.indexOf('sticker') >= 0 || mt.indexOf('gif') >= 0 ||
        mt.indexOf('call') >= 0 || mt.indexOf('ecard') >= 0 ||
        mt.indexOf('location') >= 0 || mt.indexOf('undo') >= 0 ||
        mt.indexOf('doodle') >= 0 || mt.indexOf('recommended') >= 0)) {
      return false;
    }
    var low = href.toLowerCase().split('?')[0];
    if (/\.(mp4|mov|m4a|mp3|aac|ogg|wav|webm|gif|svg|html|htm|php|aspx)$/.test(low)) {
      return false;
    }
    if (low.indexOf('/sticker/') >= 0 || low.indexOf('youtu.be/') >= 0 ||
        low.indexOf('youtube.com/') >= 0 || low.indexOf('tiktok.com/') >= 0 ||
        low.indexOf('facebook.com/') >= 0) {
      return false;
    }
    if (mt.indexOf('photo') >= 0) return true;
    return /\.(jpg|jpeg|png|webp)$/.test(low) ||
        low.indexOf('zdn.vn') >= 0 || low.indexOf('zadn.vn') >= 0 ||
        low.indexOf('dl.zalo') >= 0 || low.indexOf('photo-') >= 0;
  }

  function isRealAttachmentFileName(fname, msgType) {
    if (!fname) return false;
    var clean = String(fname).trim();
    if (!clean || clean.length > 140) return false;
    var low = clean.toLowerCase();
    if (low.indexOf('http://') >= 0 || low.indexOf('https://') >= 0) return false;
    if (isNoiseFileName(clean)) return false;
    var mt = String(msgType || '').toLowerCase();
    if (mt.indexOf('file') >= 0) return true;
    return /\.(pdf|docx?|xlsx?|pptx?|csv|tsv|txt|rtf|md|json|xml|zip|rar|7z|png|jpe?g|webp)$/i.test(clean);
  }

  function resolveMyZaloUid(mgrs) {
    try {
      if (mgrs && mgrs.friendMgr && typeof mgrs.friendMgr.getUidMe === 'function') {
        var u1 = String(mgrs.friendMgr.getUidMe() || '').trim();
        if (u1 && u1 !== '0') return u1;
      }
      if (mgrs && mgrs.convMgr && typeof mgrs.convMgr.getUidMe === 'function') {
        var u2 = String(mgrs.convMgr.getUidMe() || '').trim();
        if (u2 && u2 !== '0') return u2;
      }
      if (mgrs && mgrs.groupMgr && typeof mgrs.groupMgr.getUidMe === 'function') {
        var u3 = String(mgrs.groupMgr.getUidMe() || '').trim();
        if (u3 && u3 !== '0') return u3;
      }
      if (window.zalo_uid) return String(window.zalo_uid).trim();
    } catch (e) {}
    return '';
  }

  function messageBelongsToConversation(m, zid, isGrp, myUid) {
    if (!m || typeof m !== 'object' || !zid) return false;
    var zStr = String(zid).trim();
    var convId = String(m.convId || m.conversationId || m.threadId || m.chatId || m.groupId || '').trim();
    var fromUid = String(m.fromUid || m.uidFrom || '').trim();
    var toUid = String(m.toUid || m.idTo || '').trim();
    if (convId && convId !== '0') {
      return convId === zStr;
    }
    if (isGrp) {
      return toUid === zStr;
    }
    if (m.isGroup === true) return false;
    var peerMatch = (fromUid === zStr) || (toUid === zStr);
    if (!peerMatch) return false;
    if (fromUid && fromUid !== '0' && fromUid !== '-1' && myUid) {
      if (fromUid !== zStr && fromUid !== String(myUid)) {
        return false;
      }
    }
    return true;
  }

  function parseZaloRamMessageTextAndAtts(m) {
    var rawMsg = m ? (m.message !== undefined && m.message !== null && m.message !== '' ? m.message : (m.content || '')) : '';
    var msgType = m ? (m.msgType || m.type || '') : '';
    var text = '';
    var attachments = [];
    try {
      var obj = null;
      if (typeof rawMsg === 'string') {
        var trimmed = rawMsg.trim();
        if (trimmed.indexOf('{') === 0) {
          try {
            var parsedObj = JSON.parse(trimmed);
            if (parsedObj && typeof parsedObj === 'object') obj = parsedObj;
          } catch (e) {
            text = trimmed;
          }
        } else {
          text = trimmed;
        }
      } else if (rawMsg && typeof rawMsg === 'object') {
        obj = rawMsg;
      }

      var paramsObj = null;
      if (m && m.params) {
        if (typeof m.params === 'string' && m.params.trim().indexOf('{') === 0) {
          try { paramsObj = JSON.parse(m.params); } catch (e) {}
        } else if (typeof m.params === 'object') {
          paramsObj = m.params;
        }
      }

      var merged = obj || paramsObj;
      if (merged) {
        var pHref = paramsObj ? (paramsObj.fileUrl || paramsObj.href || paramsObj.url || paramsObj.downloadUrl || '') : '';
        var oHref = obj ? (obj.fileUrl || obj.downloadUrl || obj.hdUrl || obj.href || obj.url || obj.thumb || '') : '';
        var href = normalizeImgSrc(oHref || pHref || '');
        var oTitle = obj ? (obj.title || obj.fileName || obj.fName || obj.name || '') : '';
        var pTitle = paramsObj ? (paramsObj.fileName || paramsObj.fName || paramsObj.title || paramsObj.name || '') : '';
        var rawTitle = normalizeTitle(String(oTitle || pTitle || ''));
        var rawDesc = (obj && typeof obj.description === 'string') ? normalizeTitle(obj.description) : '';
        var mtLower = String(msgType || '').toLowerCase();
        var hrefClean = href ? href.toLowerCase().split('?')[0] : '';
        var isVoiceMsg = href && (mtLower.indexOf('voice') >= 0 || /\.(m4a|aac|mp3|ogg|opus|amr|wav)$/.test(hrefClean));
        var isVideoMsg = href && (mtLower.indexOf('video') >= 0 || /\.(mp4|mov|mkv|webm|3gp)$/.test(hrefClean));
        if (isVoiceMsg) {
          var vId = (m && (m.msgId || m.cliMsgId)) ? String(m.msgId || m.cliMsgId) : String(Date.now());
          var vExt = (hrefClean.match(/\.(m4a|aac|mp3|ogg|opus|amr|wav)$/) || [null, 'm4a'])[1];
          attachments.push({ name: 'thoai_' + vId + '.' + vExt, url: href, mimeType: 'audio/' + (vExt === 'm4a' ? 'mp4' : vExt), sizeLabel: '' });
          if (rawDesc) text = rawDesc;
        } else if (isVideoMsg) {
          var vidId = (m && (m.msgId || m.cliMsgId)) ? String(m.msgId || m.cliMsgId) : String(Date.now());
          attachments.push({ name: rawTitle && /\.(mp4|mov|mkv|webm|3gp)$/i.test(rawTitle) ? rawTitle : ('video_' + vidId + '.mp4'), url: href, mimeType: 'video/mp4', sizeLabel: '' });
          if (rawDesc) text = rawDesc;
        } else if (rawTitle && isRealAttachmentFileName(rawTitle, msgType)) {
          attachments.push({ name: rawTitle, url: href, mimeType: '', sizeLabel: '' });
          if (rawDesc) text = rawDesc;
        } else {
          if (isLikelyZaloPhotoAttachment(href, msgType)) {
            var imgId = (m && (m.msgId || m.cliMsgId)) ? String(m.msgId || m.cliMsgId) : String(Date.now());
            attachments.push({ name: 'anh_' + imgId + '.jpg', url: href, mimeType: 'image/jpeg', sizeLabel: '' });
          }
          if (rawTitle && rawDesc && rawDesc.indexOf(rawTitle) === -1 && rawTitle.indexOf(rawDesc) === -1) {
            text = rawTitle + ' - ' + rawDesc;
          } else {
            text = rawTitle || rawDesc;
          }
        }
      }
    } catch (e) {}
    return { text: text, attachments: attachments };
  }

  window.__zaloWatchScanMonitoredInBackground = async function(monitoredList) {
    try {
      if (!Array.isArray(monitoredList) || monitoredList.length === 0) return 0;
      var mgrs = getZaloWebpackManagers();
      if (!mgrs || !mgrs.convMgr || typeof mgrs.convMgr.getAllMessagesOfConversation !== 'function') {
        return 0;
      }
      var convMgr = mgrs.convMgr;
      var friendMgr = mgrs.friendMgr;
      var groupMgr = mgrs.groupMgr;
      var myUid = resolveMyZaloUid(mgrs);

      var scanned = 0;
      var maxTargets = Math.min(monitoredList.length, 20);
      for (var i = 0; i < maxTargets; i++) {
        var item = monitoredList[i];
        if (!item || !item.zaloId || !item.name) continue;
        var zid = String(item.zaloId);
        var tName = normalizeTitle(item.name);
        var isGrp = !!item.isGroup;
        var rawMsgs = null;
        try {
          rawMsgs = await convMgr.getAllMessagesOfConversation(zid);
        } catch (e) {
          continue;
        }
        var mArrRaw = Array.isArray(rawMsgs) ? rawMsgs : Object.keys(rawMsgs || {}).map(function(k) { return rawMsgs[k]; });
        var mArr = mArrRaw.filter(function(m) { return messageBelongsToConversation(m, zid, isGrp, myUid); });
        if (mArr.length === 0) continue;
        mArr.sort(function(a, b) {
          var ta = Number((a && (a.localDttm || a.sendDttm || a.serverTime)) || 0);
          var tb = Number((b && (b.localDttm || b.sendDttm || b.serverTime)) || 0);
          return ta - tb;
        });
        var recent = mArr.slice(Math.max(0, mArr.length - 60));
        var outMsgs = [];
        for (var j = 0; j < recent.length; j++) {
          var m = recent[j];
          if (!m || typeof m !== 'object') continue;
          var parsed = parseZaloRamMessageTextAndAtts(m);
          if (!parsed.text && parsed.attachments.length === 0) continue;
          var fromUid = String(m.fromUid || m.uidFrom || '').trim();
          var toUid = String(m.toUid || m.idTo || '').trim();
          var isSelf = Boolean(
            m.isSelf === true ||
            m.isOut === true ||
            m.isMyMsg === true ||
            m.isMe === true ||
            (myUid && fromUid && fromUid === myUid) ||
            fromUid === '0' ||
            fromUid === '-1' ||
            (!isGrp && zid && toUid === zid && fromUid !== zid)
          );
          var senderName = isSelf ? 'Tôi' : normalizeTitle(m.dName || '');
          if (!senderName && fromUid && friendMgr && typeof friendMgr.getDName === 'function') {
            try { senderName = normalizeTitle(friendMgr.getDName(fromUid) || ''); } catch (e) {}
          }
          if (!senderName) senderName = tName;

          var isGroupAdmin = false;
          var senderRole = '';
          if (isGrp && !isSelf && fromUid && groupMgr) {
            try {
              if (typeof groupMgr.isGroupOwner === 'function' && groupMgr.isGroupOwner(zid, fromUid)) {
                isGroupAdmin = true;
                senderRole = 'Trưởng nhóm';
              } else if (typeof groupMgr.isGroupAdmin === 'function' && groupMgr.isGroupAdmin(zid, fromUid)) {
                isGroupAdmin = true;
                senderRole = 'Phó nhóm';
              }
            } catch (e) {}
          }
          var msgId = String(m.msgId || m.cliMsgId || ('ram_' + simpleHash(zid + '|' + fromUid + '|' + parsed.text.slice(0, 50))));
          var sentAtMs = Number(m.localDttm || m.sendDttm || m.serverTime || 0);
          var timeLabel = formatHHMMFromMs(sentAtMs);
          outMsgs.push({
            id: msgId,
            targetName: tName,
            sender: senderName,
            text: parsed.text,
            timeLabel: timeLabel,
            sentAtMs: sentAtMs,
            isSelf: isSelf,
            isGroupAdmin: isGroupAdmin,
            senderRole: senderRole,
            replyToSender: (m.quote && normalizeTitle(m.quote.dName || m.quote.owner || m.quote.fromD || '')) || '',
            attachments: parsed.attachments
          });
        }
        if (outMsgs.length > 0) {
          scanned++;
          postToFlutter({
            type: 'background_chat',
            targetName: tName,
            zaloId: zid,
            messages: outMsgs
          });
        }
      }
      return scanned;
    } catch (e) {
      return 0;
    }
  };

  window.__zaloWatchBackfillMonitoredHistory = async function(monitoredList, maxPerGroup) {
    var scanned = 0;
    window.__zaloWatchIsBackfilling = true;
    try {
      if (!Array.isArray(monitoredList) || monitoredList.length === 0) {
        postToFlutter({ type: 'history_backfill_done', scanned: 0 });
        return 0;
      }
      var limitPer = Math.max(50, Math.min(600, Number(maxPerGroup) || 350));
      var mgrs = getZaloWebpackManagers();
      var convMgr = mgrs ? mgrs.convMgr : null;
      var friendMgr = mgrs ? mgrs.friendMgr : null;
      var groupMgr = mgrs ? mgrs.groupMgr : null;
      var myUid = mgrs ? resolveMyZaloUid(mgrs) : '';

      var maxTargets = Math.min(monitoredList.length, 20);
      for (var i = 0; i < maxTargets; i++) {
        var item = monitoredList[i];
        if (!item || !item.name) continue;
        var zid = String(item.zaloId || '').trim();
        var tName = normalizeTitle(item.name);
        var isGrp = !!item.isGroup;

        var readFromRam = async function() {
          if (!zid || !convMgr || typeof convMgr.getAllMessagesOfConversation !== 'function') return [];
          try {
            var rawMsgs = await convMgr.getAllMessagesOfConversation(zid);
            var mArrRaw = Array.isArray(rawMsgs) ? rawMsgs : Object.keys(rawMsgs || {}).map(function(k) { return rawMsgs[k]; });
            return mArrRaw.filter(function(m) { return messageBelongsToConversation(m, zid, isGrp, myUid); });
          } catch (e) {
            return [];
          }
        };

        var mArr = await readFromRam();
        // Nếu RAM chưa có đủ tin so với mục tiêu, tự mở nhóm & kéo chạm đỉnh (scrollTop=0) nhiều vòng để ép Zalo Web tải sâu lịch sử từ server
        if (mArr.length < limitPer) {
          try {
            if (window.__zaloWatchOpenConversation) {
              var opened = await window.__zaloWatchOpenConversation(tName, zid);
              if (opened) {
                await new Promise(function(r) { setTimeout(r, 1100); });
                mArr = await readFromRam();
                var scrollBox = document.querySelector('#messageViewScroll, #messageViewContainer [class*="scroll"], .message-view__scroll, #messageViewContainer');
                if (scrollBox && scrollBox.scrollHeight > scrollBox.clientHeight) {
                  var prevCount = mArr.length;
                  var staleRounds = 0;
                  for (var step = 0; step < 10; step++) {
                    if (mArr.length >= limitPer) break;
                    scrollBox.scrollTop = 0;
                    try { scrollBox.dispatchEvent(new Event('scroll', { bubbles: true })); } catch (e) {}
                    await new Promise(function(r) { setTimeout(r, 900); });
                    mArr = await readFromRam();
                    if (mArr.length > prevCount) {
                      prevCount = mArr.length;
                      staleRounds = 0;
                    } else {
                      staleRounds++;
                      if (staleRounds >= 2) break;
                    }
                  }
                  scrollBox.scrollTop = scrollBox.scrollHeight;
                  await new Promise(function(r) { setTimeout(r, 300); });
                }
              }
            }
          } catch (e) {}
        }

        if (mArr.length === 0) continue;
        mArr.sort(function(a, b) {
          var ta = Number((a && (a.localDttm || a.sendDttm || a.serverTime)) || 0);
          var tb = Number((b && (b.localDttm || b.sendDttm || b.serverTime)) || 0);
          return ta - tb;
        });
        var sliceArr = mArr.slice(Math.max(0, mArr.length - limitPer));
        var outMsgs = [];
        for (var j = 0; j < sliceArr.length; j++) {
          var m = sliceArr[j];
          if (!m || typeof m !== 'object') continue;
          var parsed = parseZaloRamMessageTextAndAtts(m);
          if (!parsed.text && parsed.attachments.length === 0) continue;
          var fromUid = String(m.fromUid || m.uidFrom || '').trim();
          var toUid = String(m.toUid || m.idTo || '').trim();
          var isSelf = Boolean(
            m.isSelf === true ||
            m.isOut === true ||
            m.isMyMsg === true ||
            m.isMe === true ||
            (myUid && fromUid && fromUid === myUid) ||
            fromUid === '0' ||
            fromUid === '-1' ||
            (!isGrp && zid && toUid === zid && fromUid !== zid)
          );
          var senderName = isSelf ? 'Tôi' : normalizeTitle(m.dName || '');
          if (!senderName && fromUid && friendMgr && typeof friendMgr.getDName === 'function') {
            try { senderName = normalizeTitle(friendMgr.getDName(fromUid) || ''); } catch (e) {}
          }
          if (!senderName) senderName = tName;

          var isGroupAdmin = false;
          var senderRole = '';
          if (isGrp && !isSelf && fromUid && groupMgr) {
            try {
              if (typeof groupMgr.isGroupOwner === 'function' && groupMgr.isGroupOwner(zid, fromUid)) {
                isGroupAdmin = true;
                senderRole = 'Trưởng nhóm';
              } else if (typeof groupMgr.isGroupAdmin === 'function' && groupMgr.isGroupAdmin(zid, fromUid)) {
                isGroupAdmin = true;
                senderRole = 'Phó nhóm';
              }
            } catch (e) {}
          }
          var msgId = String(m.msgId || m.cliMsgId || ('ram_' + simpleHash(zid + '|' + fromUid + '|' + parsed.text.slice(0, 50))));
          var sentAtMs = Number(m.localDttm || m.sendDttm || m.serverTime || 0);
          var timeLabel = formatHHMMFromMs(sentAtMs);
          outMsgs.push({
            id: msgId,
            targetName: tName,
            sender: senderName,
            text: parsed.text,
            timeLabel: timeLabel,
            sentAtMs: sentAtMs,
            isSelf: isSelf,
            isGroupAdmin: isGroupAdmin,
            senderRole: senderRole,
            replyToSender: (m.quote && normalizeTitle(m.quote.dName || m.quote.owner || m.quote.fromD || '')) || '',
            attachments: parsed.attachments
          });
        }
        if (outMsgs.length > 0) {
          scanned++;
          postToFlutter({
            type: 'history_backfill',
            targetName: tName,
            zaloId: zid,
            messages: outMsgs
          });
        }
      }
    } catch (e) {
    } finally {
      window.__zaloWatchIsBackfilling = false;
      window.__zaloWatchSwitchingUntil = Date.now() + 1800;
    }
    postToFlutter({ type: 'history_backfill_done', scanned: scanned });
    return scanned;
  };

  window.__zaloWatchScanConversations = async function(forceFullCatalog) {
    try {
      tryAutoClickActivateDialog();
      var memCatalog = await extractMemoryCatalog();
      var rawItems = Array.from(document.querySelectorAll(
        '#conversationListId .msg-item, #conversationListId [role="listitem"], .conv-item, [data-id^="div_Tab_"]'
      ));
      var itemSet = new Set(rawItems);
      var items = rawItems.filter(function(el) {
        if (!el) return false;
        if (el.closest('#messageView, #messageViewContainer, .chat-content, [id^="bb_msg_"]')) return false;
        var p = el.parentElement;
        while (p) {
          if (itemSet.has(p)) return false;
          p = p.parentElement;
        }
        return true;
      });
      var results = [];
      var seen = {};
      items.forEach(function(el) {
        var titleNode = el.querySelector(
          '.conv-item-title__name, [data-id="lbl_Conv_Name"], .conv-name, .conv-item-title .truncate, [class*="conv-item-title"] .truncate'
        );
        var name = titleNode
          ? normalizeTitle(titleNode.getAttribute('title') || titleNode.innerText || titleNode.textContent || '')
          : '';
        if (!name) return;

        var msgEl = el.querySelector('.conv-item-body__main, .conv-message, [class*="last-msg"], [class*="preview"]');
        var preview = msgEl ? normalizeTitle(msgEl.innerText || '') : '';
        if (!isValidConversationName(name, preview)) return;

        var key = name.toLowerCase();
        if (seen[key]) return;
        seen[key] = true;

        var badgeEl = el.querySelector('.conv-unread, .unread-count, [class*="unread"], [class*="badge"]');
        var unread = badgeEl ? parseInt((badgeEl.innerText || '0').replace(/\D/g, ''), 10) || 0 : 0;

        var rowUidEl = el.querySelector('img[data-ava-uid], [data-ava-uid]');
        var rowUid = rowUidEl ? (rowUidEl.getAttribute('data-ava-uid') || '').trim() : '';
        var memInfo = (rowUid && memCatalog.byId[rowUid]) || memCatalog.byName[key] || null;
        if (memCatalog.items.length > 0 && !rowUid && !memInfo) return;
        var isGroup = memInfo
          ? !!memInfo.isGroup
          : (!!el.querySelector('[class*="group"], .fa-users, [data-id*="Group"]') || name.indexOf(',') !== -1);
        var isGroupAccurate = !!memInfo;
        var avatarUrl = extractAvatarUrl(el);
        var avatarUrls = (memInfo && Array.isArray(memInfo.avatarUrls)) ? memInfo.avatarUrls : [];
        if ((!avatarUrl || isAvatarUrlExpired(avatarUrl)) && memInfo && memInfo.avatarUrl) {
          avatarUrl = memInfo.avatarUrl;
        }
        if (avatarUrls.length >= 2 && isGroup && memInfo && !memInfo.avatarUrl) {
          avatarUrl = '';
        }

        results.push({
          id: name,
          zaloId: (memInfo && memInfo.zaloId) || rowUid || '',
          name: (memInfo && memInfo.name) || name,
          aliasName: (memInfo && memInfo.aliasName) || '',
          avatarUrl: avatarUrl,
          avatarUrls: avatarUrls,
          memberCount: (memInfo && memInfo.memberCount) || 0,
          isPinned: !!(memInfo && memInfo.isPinned),
          isGroup: isGroup,
          isGroupAccurate: isGroupAccurate,
          fromCatalog: false,
          lastMessagePreview: preview,
          unreadCount: Math.max(unread, (memInfo && memInfo.unreadCount) || 0)
        });
      });

      var nowTs = Date.now();
      var shouldPushCatalog = !!forceFullCatalog || (nowTs - (window.__zaloWatchLastCatalogPushTs || 0) > 30000);
      if (shouldPushCatalog && memCatalog.items.length > 0) {
        window.__zaloWatchLastCatalogPushTs = nowTs;
        for (var mIdx = 0; mIdx < memCatalog.items.length; mIdx++) {
          var ci = memCatalog.items[mIdx];
          var ck = ci.name.toLowerCase();
          if (seen[ck]) continue;
          seen[ck] = true;
          results.push(ci);
        }
      }

      if (results.length > 0) {
        postToFlutter({ type: 'conversations', items: results });
      }
      return results.length;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'scanConversations: ' + e.message });
      return 0;
    }
  };

  function resolveActiveGroupId(targetName) {
    try {
      var headerEl = document.querySelector('#header, .chat-header, header');
      if (headerEl) {
        var uidEl = headerEl.querySelector('img[data-ava-uid], [data-ava-uid]');
        if (uidEl) {
          var u = (uidEl.getAttribute('data-ava-uid') || '').trim();
          if (u) return u;
        }
      }
      var mgrs = getZaloWebpackManagers();
      if (mgrs && mgrs.groupMgr && typeof mgrs.groupMgr.getGroupsListSync === 'function' && targetName) {
        var low = targetName.toLowerCase();
        var gs = mgrs.groupMgr.getGroupsListSync() || [];
        var gArr = Array.isArray(gs) ? gs : Object.keys(gs).map(function(k) { return gs[k]; });
        for (var i = 0; i < gArr.length; i++) {
          var g = gArr[i];
          if (g && normalizeTitle(g.displayName || g.name || '').toLowerCase() === low) {
            return String(g.userId || g.groupId || g.id || '');
          }
        }
      }
    } catch (e) {}
    return '';
  }

  function collectActiveChatMessages(targetName) {
      var activeGroupId = resolveActiveGroupId(targetName);
      var myUid = resolveMyZaloUid(getZaloWebpackManagers());
      var rawNodes = Array.from(document.querySelectorAll(
        '[id^="bb_msg_"], [data-id^="div_ReceivedMsg_"], [data-id^="div_SentMsg_"], .chat-item'
      ));

      // Loại bỏ node con trùng lặp khi cả container .chat-item và #bb_msg_ bên trong cùng match
      var nodeSet = new Set(rawNodes);
      var msgNodes = rawNodes.filter(function(node) {
        var p = node.parentElement;
        while (p) {
          if (nodeSet.has(p)) return false;
          p = p.parentElement;
        }
        return true;
      });

      var messages = [];
      var startIdx = Math.max(0, msgNodes.length - 60);
      var lastSender = '';
      var lastIsAdmin = false;
      var lastRole = '';

      for (var i = startIdx; i < msgNodes.length; i++) {
        var node = msgNodes[i];
        var senderUid = extractSenderUidFromNode(node);
        var isSelf = (myUid && senderUid && senderUid === myUid) ||
                     node.classList.contains('me') ||
                     (node.getAttribute('data-id') || '').indexOf('SentMsg') !== -1 ||
                     !!node.closest('.me') ||
                     !!node.querySelector('[data-id^="div_SentMsg_"], .card--me, .chat-item.me');

        var senderEl = node.querySelector('.message-sender-name, .chat-sender, [class*="sender-name"]');
        var rawSender = senderEl ? normalizeTitle(senderEl.innerText || '') : '';
        var roleInfo = detectAdminRole(node, activeGroupId);

        var sender = '';
        var isGroupAdmin = false;
        var senderRole = '';

        if (isSelf) {
          sender = 'Tôi';
          lastSender = 'Tôi';
          lastIsAdmin = false;
          lastRole = '';
        } else if (rawSender) {
          sender = rawSender;
          isGroupAdmin = roleInfo.isAdmin;
          senderRole = roleInfo.role;
          lastSender = sender;
          lastIsAdmin = isGroupAdmin;
          lastRole = senderRole;
        } else if (lastSender && lastSender !== 'Tôi') {
          sender = lastSender;
          isGroupAdmin = roleInfo.isAdmin || lastIsAdmin;
          senderRole = roleInfo.role || lastRole;
        } else {
          sender = targetName;
          isGroupAdmin = roleInfo.isAdmin;
          senderRole = roleInfo.role;
        }

        var timeEl = node.querySelector('.card-send-time__sendTime, .chat-time, span[class*="sendTime"], [data-id*="Time"]');
        var timeLabel = timeEl ? extractTimeHHMM(timeEl.innerText || timeEl.textContent || '') : '';
        if (!timeLabel) {
          timeLabel = extractTimeHHMM(node.innerText || '');
        }

        var textEl = node.querySelector(
          '.text, .text-is-message, [data-component="message-text-content"], .card--text, [data-id="div_ReceivedMsg_Text"], [data-id="div_SentMsg_Text"], .message-content'
        );
        var text = extractCleanNodeText(textEl || node, sender);

        var attachments = [];
        var seenAtts = {};
        var fileCards = node.querySelectorAll('.card--file, [data-id*="File"], a[download], a[href*="zdn.vn"], a[href*="blob:"]');
        fileCards.forEach(function(fc) {
          var fNameEl = fc.querySelector('.file-message__name, .file-name, [class*="file-name"], .truncate');
          var fName = fNameEl ? normalizeTitle(fNameEl.getAttribute('title') || fNameEl.innerText || '') : '';
          if (!fName && fc.tagName === 'A') {
            fName = normalizeTitle(fc.getAttribute('download') || fc.getAttribute('title') || fc.innerText || '');
          }
          var href = fc.getAttribute('href') || (fc.querySelector('a[href]') ? fc.querySelector('a[href]').getAttribute('href') : '') || '';
          if (!fName && href) {
            fName = (href.split('/').pop() || '').split('?')[0];
          }
          if (isNoiseFileName(fName)) return;
          var key = fName.toLowerCase();
          if (seenAtts[key]) return;
          seenAtts[key] = true;
          attachments.push({ name: fName, url: href, mimeType: '', sizeLabel: '' });
        });

        var imgs = node.querySelectorAll('img[src*="zdn.vn"], img[src^="blob:"]');
        imgs.forEach(function(img, imgIdx) {
          var src = img.getAttribute('src') || '';
          if (src && img.width > 80 && img.height > 80) {
            var imgName = 'image_' + i + '_' + imgIdx + '.jpg';
            if (!seenAtts[imgName]) {
              seenAtts[imgName] = true;
              attachments.push({ name: imgName, url: src, mimeType: 'image/jpeg', sizeLabel: '' });
            }
          }
        });

        var msgId = node.id || node.getAttribute('data-qid') ||
          ('h_' + simpleHash(sender + '|' + timeLabel + '|' + text.slice(0, 60) + '|' + attachments.map(function(a) { return a.name; }).join(',')));

        if (text || attachments.length > 0) {
          messages.push({
            id: msgId,
            targetName: targetName,
            sender: sender,
            text: text,
            timeLabel: timeLabel,
            isSelf: isSelf,
            isGroupAdmin: isGroupAdmin,
            senderRole: senderRole,
            replyToSender: (function() {
              try {
                var qEl = node.querySelector('.quote-banner__sender, .quote-name, .msg-quote__sender, [data-id*="quote"] .truncate, .quote-text-container .truncate');
                if (qEl) {
                  var qn = normalizeTitle(qEl.innerText || qEl.textContent || '');
                  if (qn && qn.length >= 2 && qn.length <= 50) return qn;
                }
              } catch (e) {}
              return '';
            })(),
            attachments: attachments
          });
        }
      }

      return messages;
  }

  window.__zaloWatchScanActiveChat = function() {
    try {
      if (window.__zaloWatchIsBackfilling || Date.now() < (window.__zaloWatchSwitchingUntil || 0)) {
        return 0;
      }
      var targetName = getActiveChatFullName();
      if (!targetName) {
        postToFlutter({ type: 'active_chat', targetName: '', messages: [] });
        return 0;
      }
      var messages = collectActiveChatMessages(targetName);
      var headerEl = document.querySelector('#header, .chat-header, header');
      var headerAvatar = headerEl ? extractAvatarUrl(headerEl) : '';
      postToFlutter({
        type: 'active_chat',
        targetName: targetName,
        avatarUrl: headerAvatar,
        messages: messages
      });
      return messages.length;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'scanActiveChat: ' + e.message });
      return 0;
    }
  };

  window.__zaloWatchCollectChatHistoryForLearn = async function(targetName) {
    try {
      var wanted = normalizeTitle(targetName);
      if (!wanted) {
        postToFlutter({ type: 'learn_chat_history', ok: false, targetName: '', messages: [] });
        return false;
      }
      var current = getActiveChatFullName();
      if (!current || current.toLowerCase() !== wanted.toLowerCase()) {
        var opened = await window.__zaloWatchOpenConversation(wanted);
        if (!opened) {
          postToFlutter({ type: 'learn_chat_history', ok: false, targetName: wanted, messages: [] });
          return false;
        }
        await new Promise(function(r) { setTimeout(r, 1200); });
      }
      try {
        var scrollBox = document.querySelector('#messageViewScroll, #messageViewContainer [class*="scroll"], .message-view__scroll, #messageViewContainer');
        if (scrollBox && scrollBox.scrollHeight > scrollBox.clientHeight) {
          var prevHeight = scrollBox.scrollHeight;
          var staleH = 0;
          for (var lStep = 0; lStep < 8; lStep++) {
            scrollBox.scrollTop = 0;
            try { scrollBox.dispatchEvent(new Event('scroll', { bubbles: true })); } catch (e) {}
            await new Promise(function(r) { setTimeout(r, 850); });
            var curH = scrollBox.scrollHeight;
            if (curH > prevHeight + 40) {
              prevHeight = curH;
              staleH = 0;
            } else {
              staleH++;
              if (staleH >= 2) break;
            }
          }
          scrollBox.scrollTop = scrollBox.scrollHeight;
          await new Promise(function(r) { setTimeout(r, 350); });
        }
      } catch (e) {}
      var finalTitle = getActiveChatFullName() || wanted;
      var msgs = [];
      try {
        var mgrs = getZaloWebpackManagers();
        var convMgr = mgrs ? mgrs.convMgr : null;
        var friendMgr = mgrs ? mgrs.friendMgr : null;
        var groupMgr = mgrs ? mgrs.groupMgr : null;
        var myUid = mgrs ? resolveMyZaloUid(mgrs) : '';
        var matchedZid = '';
        var matchedIsGrp = false;
        var titleLow = finalTitle.toLowerCase();
        var wantedLow = wanted.toLowerCase();
        if (groupMgr && typeof groupMgr.getAllGroups === 'function') {
          var gs = groupMgr.getAllGroups() || {};
          var gList = Array.isArray(gs) ? gs : Object.keys(gs).map(function(k) { return gs[k]; });
          for (var gi = 0; gi < gList.length; gi++) {
            var g = gList[gi];
            if (!g) continue;
            var gn = normalizeTitle(g.name || g.groupName || '').toLowerCase();
            if (gn && (gn === titleLow || gn === wantedLow)) {
              matchedZid = String(g.groupId || g.id || g.gid || '').trim();
              matchedIsGrp = true;
              break;
            }
          }
        }
        if (!matchedZid && friendMgr && typeof friendMgr.getAllFriends === 'function') {
          var fs = friendMgr.getAllFriends() || {};
          var fList = Array.isArray(fs) ? fs : Object.keys(fs).map(function(k) { return fs[k]; });
          for (var fi = 0; fi < fList.length; fi++) {
            var fr = fList[fi];
            if (!fr) continue;
            var fn = normalizeTitle(fr.displayName || fr.dName || fr.zaloName || fr.name || '').toLowerCase();
            if (fn && (fn === titleLow || fn === wantedLow)) {
              matchedZid = String(fr.userId || fr.uid || fr.id || '').trim();
              matchedIsGrp = false;
              break;
            }
          }
        }
        if (matchedZid && convMgr && typeof convMgr.getAllMessagesOfConversation === 'function') {
          var rawM = await convMgr.getAllMessagesOfConversation(matchedZid);
          var arrRaw = Array.isArray(rawM) ? rawM : Object.keys(rawM || {}).map(function(k) { return rawM[k]; });
          var arr = arrRaw.filter(function(m) { return messageBelongsToConversation(m, matchedZid, matchedIsGrp, myUid); });
          arr.sort(function(a, b) {
            return Number((a && (a.localDttm || a.sendDttm || a.serverTime)) || 0) -
                   Number((b && (b.localDttm || b.sendDttm || b.serverTime)) || 0);
          });
          var sliceM = arr.slice(Math.max(0, arr.length - 400));
          for (var mi = 0; mi < sliceM.length; mi++) {
            var m = sliceM[mi];
            if (!m || typeof m !== 'object') continue;
            var parsed = parseZaloRamMessageTextAndAtts(m);
            if (!parsed.text && parsed.attachments.length === 0) continue;
            var fromUid = String(m.fromUid || m.uidFrom || '').trim();
            var toUid = String(m.toUid || m.idTo || '').trim();
            var isSelf = Boolean(
              m.isSelf === true || m.isOut === true || m.isMyMsg === true || m.isMe === true ||
              (myUid && fromUid && fromUid === myUid) || fromUid === '0' || fromUid === '-1' ||
              (!matchedIsGrp && matchedZid && toUid === matchedZid && fromUid !== matchedZid)
            );
            var sName = isSelf ? 'Tôi' : normalizeTitle(m.dName || '');
            if (!sName && fromUid && friendMgr && typeof friendMgr.getDName === 'function') {
              try { sName = normalizeTitle(friendMgr.getDName(fromUid) || ''); } catch (e) {}
            }
            if (!sName) sName = finalTitle;
            var sentAtMs = Number(m.localDttm || m.sendDttm || m.serverTime || 0);
            msgs.push({
              id: String(m.msgId || m.cliMsgId || ('ram_' + simpleHash(matchedZid + '|' + fromUid + '|' + parsed.text.slice(0, 50)))),
              targetName: finalTitle,
              sender: sName,
              text: parsed.text,
              timeLabel: formatHHMMFromMs(sentAtMs),
              sentAtMs: sentAtMs,
              isSelf: isSelf,
              attachments: parsed.attachments
            });
          }
        }
      } catch (e) {}
      if (msgs.length < 15) {
        var domMsgs = collectActiveChatMessages(finalTitle);
        if (domMsgs.length > msgs.length) msgs = domMsgs;
      }
      postToFlutter({
        type: 'learn_chat_history',
        ok: true,
        targetName: wanted,
        resolvedTitle: finalTitle,
        messages: msgs
      });
      return true;
    } catch (e) {
      postToFlutter({ type: 'learn_chat_history', ok: false, targetName: targetName || '', messages: [], error: e.message });
      return false;
    }
  };

  window.__zaloWatchClickFileDownload = function(fileName) {
    try {
      var wanted = normalizeTitle(fileName).toLowerCase();
      if (!wanted) return false;
      var cards = document.querySelectorAll('.card--file, [data-id*="File"], [class*="file-message"]');
      for (var i = 0; i < cards.length; i++) {
        var card = cards[i];
        var txt = normalizeTitle(card.innerText || card.textContent || '').toLowerCase();
        var titleEl = card.querySelector('[title]');
        var titleAttr = titleEl ? normalizeTitle(titleEl.getAttribute('title') || '').toLowerCase() : '';
        if (txt.indexOf(wanted) !== -1 || titleAttr === wanted) {
          var dlBtn = card.querySelector(
            '[data-id*="Download"], [title*="Tải"], [title*="Lưu"], .fa-download, [class*="download"], button'
          );
          if (dlBtn) {
            dlBtn.click();
            return true;
          }
          card.click();
          return true;
        }
      }
      return false;
    } catch (e) {
      return false;
    }
  };

  window.__zaloWatchFetchFileBase64 = async function(fileUrl, fileName, targetName, sender) {
    try {
      var res = null;
      try {
        res = await fetch(fileUrl, { credentials: 'include' });
      } catch (e1) {
        // Fallback không gửi credentials khi CDN Zalo/bên thứ 3 chặn CORS với credentials: include
        res = await fetch(fileUrl, { credentials: 'omit', mode: 'cors' });
      }
      if (!res || !res.ok) {
        postToFlutter({ type: 'fetch_file_skipped', fileName: fileName || '', message: 'HTTP ' + (res ? res.status : 0) });
        return;
      }
      var blob = await res.blob();
      if (!blob || blob.size === 0) {
        postToFlutter({ type: 'fetch_file_skipped', fileName: fileName || '', message: 'empty' });
        return;
      }
      var reader = new FileReader();
      reader.onloadend = function() {
        var dataUrl = reader.result || '';
        var base64 = dataUrl.toString().split(',')[1] || '';
        postToFlutter({
          type: 'file_data',
          fileName: fileName,
          mimeType: blob.type || '',
          targetName: targetName,
          sender: sender,
          base64: base64
        });
      };
      reader.readAsDataURL(blob);
    } catch (e) {
      postToFlutter({ type: 'fetch_file_skipped', fileName: fileName || '', message: 'fetchFile: ' + (e && e.message ? e.message : 'failed') });
    }
  };

  function dispatchEnterKey(el) {
    ['keydown', 'keypress', 'keyup'].forEach(function(evtType) {
      var ev = new KeyboardEvent(evtType, {
        bubbles: true,
        cancelable: true,
        key: 'Enter',
        code: 'Enter',
        keyCode: 13,
        which: 13
      });
      el.dispatchEvent(ev);
    });
  }

  function clickZaloSendButton() {
    var sendEl = document.querySelector(
      '[data-id="btn_Send_Msg"], [data-id="btn_Chat_Send"], [data-translate-title="STR_SEND"], .send-btn-chatbar, .chat-input-btn-send, [title="Gửi"], [title*="Gửi"], a.send-btn, .z-send-btn, i.fa-send, i.fa-send-o, i.fa-Sent-msg_24_Filled, .fa-Sent-msg_24_Filled'
    );
    if (!sendEl) {
      var bar = document.querySelector('#chat-input-content-id, .chat-input-container, .chat-input-v2, #chatInput');
      if (bar) {
        var btns = bar.querySelectorAll('div[role="button"], button, a, .icon-only');
        for (var i = btns.length - 1; i >= 0; i--) {
          var t = ((btns[i].getAttribute('title') || '') + ' ' + (btns[i].getAttribute('data-id') || '') + ' ' + (btns[i].className || '')).toLowerCase();
          if (t.indexOf('send') !== -1 || t.indexOf('gửi') !== -1 || t.indexOf('sent') !== -1) {
            sendEl = btns[i];
            break;
          }
        }
      }
    }
    if (!sendEl) return false;
    var clickable = sendEl.closest('button, a, div[role="button"], .send-btn-chatbar, .chat-input-btn-send') || sendEl;
    try {
      clickable.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true }));
      clickable.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true }));
    } catch (e) {}
    clickable.click();
    return true;
  }

  function getEditorText(input, richBox) {
    var raw = (input ? (input.innerText || input.textContent || '') : '') ||
      (richBox ? (richBox.innerText || richBox.textContent || '') : '');
    return raw.replace(/[\u200B\u00A0\s]+/g, '').trim();
  }

  function findMessageBubbleForQuote(quoteId, quoteText) {
    if (quoteId) {
      var byId = document.getElementById(quoteId);
      if (byId) return byId;
      try {
        var byQid = document.querySelector('[data-qid="' + quoteId.replace(/"/g, '') + '"]');
        if (byQid) return byQid;
      } catch (e) {}
    }
    var wanted = normalizeTitle(quoteText || '').toLowerCase();
    if (!wanted || wanted.length < 2) return null;
    var snippet = wanted.slice(0, 40);
    var nodes = Array.from(document.querySelectorAll(
      '[id^="bb_msg_"], [data-id^="div_ReceivedMsg_"], .chat-item'
    ));
    for (var i = nodes.length - 1; i >= 0; i--) {
      var n = nodes[i];
      if (n.classList.contains('me') || (n.getAttribute('data-id') || '').indexOf('SentMsg') !== -1) {
        continue;
      }
      var txt = normalizeTitle(n.innerText || n.textContent || '').toLowerCase();
      if (txt.indexOf(snippet) !== -1) {
        return n;
      }
    }
    return null;
  }

  function triggerZaloQuoteOnBubble(bubble, cb) {
    if (!bubble) {
      cb(false);
      return;
    }
    try {
      bubble.scrollIntoView({ block: 'center' });
      var rect = bubble.getBoundingClientRect();
      var cx = rect.left + Math.min(rect.width * 0.5, 80);
      var cy = rect.top + Math.min(rect.height * 0.5, 24);
      ['mouseenter', 'mouseover', 'mousemove'].forEach(function(evName) {
        bubble.dispatchEvent(new MouseEvent(evName, {
          bubbles: true,
          cancelable: true,
          clientX: cx,
          clientY: cy
        }));
      });
    } catch (e) {}

    setTimeout(function() {
      var quoteBtn = bubble.querySelector(
        '[data-id*="Quote"], [data-translate-title="STR_QUOTE"], [title="Trả lời"], [title*="Trả lời"], [title*="Quote"], .fa-Reply_24_Line, i.fa-quote'
      ) || document.querySelector(
        '.message-action-list [data-id*="Quote"], .message-action-list [title*="Trả lời"], .message-action-list [title*="Quote"], .msg-action-bar [title*="Trả lời"]'
      );
      if (quoteBtn) {
        var clickTarget = quoteBtn.closest('button, a, div[role="button"], .z--btn') || quoteBtn;
        clickTarget.click();
        setTimeout(function() { cb(true); }, 220);
        return;
      }
      // Fallback: menu chuột phải trên bong bóng tin nhắn -> bấm "Trả lời"
      try {
        var r2 = bubble.getBoundingClientRect();
        bubble.dispatchEvent(new MouseEvent('contextmenu', {
          bubbles: true,
          cancelable: true,
          button: 2,
          clientX: r2.left + 24,
          clientY: r2.top + 16
        }));
      } catch (e) {}
      setTimeout(function() {
        var menuItems = document.querySelectorAll('.zmenu-item, [role="menuitem"], .popover-v2 .truncate, .z-menu-item');
        for (var i = 0; i < menuItems.length; i++) {
          var label = normalizeTitle(menuItems[i].innerText || menuItems[i].textContent || '').toLowerCase();
          if (label === 'trả lời' || label === 'quote' || label === 'reply') {
            var mi = menuItems[i].closest('.zmenu-item, [role="menuitem"], .z-menu-item') || menuItems[i];
            mi.click();
            setTimeout(function() { cb(true); }, 220);
            return;
          }
        }
        cb(false);
      }, 220);
    }, 220);
  }

  function sendSingleReplyNow(replyText, quoteId, quoteText, onDone) {
    try {
      var baseText = (replyText || '').trim();
      if (!baseText) {
        if (onDone) onDone(false);
        return false;
      }

      var hasQuoteReq = !!(quoteId || quoteText);
      var bubble = hasQuoteReq ? findMessageBubbleForQuote(quoteId, quoteText) : null;

      var proceedFillAndSend = function(quotedNative) {
        var text = baseText;
        if (hasQuoteReq && !quotedNative && quoteText) {
          var shortQ = quoteText.trim();
          if (shortQ.length > 45) shortQ = shortQ.slice(0, 45) + '...';
          text = '↩ "' + shortQ + '": ' + baseText;
        }

        var richBox = document.querySelector('#richInput');
        var input = document.querySelector(
          '#input_line_0, #richInput [contenteditable="true"], #richInput, div[contenteditable="true"][id*="input"], div[contenteditable="true"][role="textbox"], div[contenteditable="true"]'
        );
        if (!input) {
          postToFlutter({ type: 'error', message: 'Không tìm thấy ô nhập tin nhắn Zalo Web để tự trả lời.' });
          if (onDone) onDone(false);
          return;
        }

        window.__zaloWatchAllowFocus = true;
        if (richBox) {
          try { richBox.click(); } catch (e) {}
        }
        input.click();
        input.focus();

        try {
          var range = document.createRange();
          range.selectNodeContents(input);
          var sel = window.getSelection();
          if (sel) {
            sel.removeAllRanges();
            sel.addRange(range);
          }
        } catch (e) {}

        // Cách 1 (Ưu tiên cho React editor Zalo Web): ClipboardEvent paste
        try {
          var dt = new DataTransfer();
          dt.setData('text/plain', text);
          var pasteEvt = new ClipboardEvent('paste', {
            bubbles: true,
            cancelable: true,
            clipboardData: dt
          });
          input.dispatchEvent(pasteEvt);
          if (getEditorText(input, richBox).length === 0 && richBox && richBox !== input) {
            richBox.dispatchEvent(pasteEvt);
          }
        } catch (e) {}

        // Cách 2: execCommand insertText
        if (getEditorText(input, richBox).length === 0) {
          try {
            document.execCommand('selectAll', false, null);
            document.execCommand('insertText', false, text);
          } catch (e) {}
        }

        // Cách 3: Gán trực tiếp + beforeinput + input event
        if (getEditorText(input, richBox).length === 0) {
          try {
            input.dispatchEvent(new InputEvent('beforeinput', {
              bubbles: true,
              cancelable: true,
              inputType: 'insertText',
              data: text
            }));
          } catch (e) {}
          input.textContent = text;
          input.dispatchEvent(new InputEvent('input', {
            bubbles: true,
            cancelable: true,
            inputType: 'insertText',
            data: text
          }));
          input.dispatchEvent(new Event('change', { bubbles: true }));
        }

        setTimeout(function() {
          var clicked = clickZaloSendButton();
          if (!clicked) {
            dispatchEnterKey(input);
            if (richBox && richBox !== input) dispatchEnterKey(richBox);
          }

          setTimeout(function() {
            if (getEditorText(input, richBox).length > 0) {
              dispatchEnterKey(input);
              if (richBox && richBox !== input) dispatchEnterKey(richBox);
              clickZaloSendButton();
            }
            setTimeout(function() {
              var finalRem = getEditorText(input, richBox);
              window.__zaloWatchAllowFocus = false;
              if (finalRem.length === 0) {
                postToFlutter({
                  type: 'reply_sent',
                  ok: true,
                  text: text,
                  quoteText: quoteText || ''
                });
                if (onDone) onDone(true);
              } else {
                postToFlutter({
                  type: 'error',
                  message: 'Đã điền tin trả lời vào ô chat nhưng Zalo Web chưa bấm Gửi được. Hãy kiểm tra kết nối hoặc mở thẳng nhóm.'
                });
                if (onDone) onDone(false);
              }
            }, 320);
          }, 300);
        }, 320);
      };

      if (hasQuoteReq && bubble) {
        triggerZaloQuoteOnBubble(bubble, proceedFillAndSend);
      } else {
        proceedFillAndSend(false);
      }
      return true;
    } catch (e) {
      window.__zaloWatchAllowFocus = false;
      postToFlutter({ type: 'error', message: 'sendReply: ' + e.message });
      if (onDone) onDone(false);
      return false;
    }
  }

  function getZaloMsgTextConst() {
    try {
      if (typeof window.__zaloWatchMsgTextConst === 'number') {
        return window.__zaloWatchMsgTextConst;
      }
      if (window.webpackJsonp && typeof window.webpackJsonp.push === 'function') {
        var req = null;
        var mid = '__zwc_' + Date.now() + '_' + Math.floor(Math.random() * 1000);
        var mm = {};
        mm[mid] = function(m, e, r) { req = r; };
        window.webpackJsonp.push([[mid], mm, [[mid]]]);
        if (req && req.c) {
          var ks = Object.keys(req.c);
          for (var i = 0; i < ks.length; i++) {
            var ex = req.c[ks[i]] && req.c[ks[i]].exports;
            if (ex && typeof ex === 'object' && ('MSG_TEXT' in ex) && ('GROUPID_PREFIX' in ex)) {
              window.__zaloWatchMsgTextConst = ex.MSG_TEXT;
              return ex.MSG_TEXT;
            }
          }
        }
      }
    } catch (e) {}
    return 1;
  }

  function getZaloChatController() {
    try {
      if (window.__zaloWatchChatCtrl && typeof window.__zaloWatchChatCtrl._processSendMessage === 'function') {
        return window.__zaloWatchChatCtrl;
      }
      var seed = document.querySelector('img.a-child, #conversationListId, #richInput');
      if (!seed) return null;
      var fk = Object.keys(seed).find(function(k) {
        return k.indexOf('__reactFiber$') === 0 || k.indexOf('__reactInternalInstance$') === 0;
      });
      if (!fk) return null;
      var top = seed[fk];
      while (top && top.return) top = top.return;
      var seen = new Set();
      var q = [top];
      while (q.length > 0 && seen.size < 2500) {
        var c = q.shift();
        if (!c || typeof c !== 'object' || seen.has(c)) continue;
        seen.add(c);
        var sn = c.stateNode;
        if (sn && typeof sn === 'object') {
          if (typeof sn._sendMessage === 'function' && typeof sn._processSendMessage === 'function') {
            window.__zaloWatchChatCtrl = sn;
            return sn;
          }
          if (sn.chatController && typeof sn.chatController._processSendMessage === 'function') {
            window.__zaloWatchChatCtrl = sn.chatController;
            return sn.chatController;
          }
          var sks = Object.keys(sn);
          for (var i = 0; i < sks.length; i++) {
            var cand = sn[sks[i]];
            if (cand && typeof cand === 'object' && typeof cand._processSendMessage === 'function') {
              window.__zaloWatchChatCtrl = cand;
              return cand;
            }
          }
        }
        if (c.child) q.push(c.child);
        if (c.sibling) q.push(c.sibling);
      }
    } catch (e) {}
    return null;
  }

  async function sendViaZaloChatController(zaloId, replyText, quoteText) {
    try {
      var cleanId = (zaloId || '').toString().trim();
      var baseText = (replyText || '').trim();
      if (!cleanId || !baseText) return false;
      var chatCtrl = getZaloChatController();
      if (!chatCtrl || typeof chatCtrl._processSendMessage !== 'function') return false;
      var mgrs = getZaloWebpackManagers();
      var convInfo = { userId: cleanId };
      if (mgrs && mgrs.convMgr && typeof mgrs.convMgr.getConversation === 'function') {
        try {
          var fetched = await mgrs.convMgr.getConversation(cleanId);
          if (fetched && typeof fetched === 'object') convInfo = fetched;
        } catch (e) {}
      }
      var finalText = baseText;
      if (quoteText && quoteText.trim()) {
        var sq = quoteText.trim();
        if (sq.length > 45) sq = sq.slice(0, 45) + '...';
        finalText = '↩ "' + sq + '": ' + baseText;
      }
      var msgType = getZaloMsgTextConst();
      chatCtrl._processSendMessage(msgType, finalText, [], false, false, convInfo, false);
      postToFlutter({
        type: 'reply_sent',
        ok: true,
        via: 'ram_api',
        text: finalText,
        quoteText: quoteText || ''
      });
      return true;
    } catch (e) {
      return false;
    }
  }

  async function ensureActiveConversationMatches(targetName, zaloId) {
    var wanted = (targetName || '').toString().trim();
    if (!wanted) return true;
    var activeNow = getActiveChatFullName();
    if (activeNow && titlesMatch(activeNow, wanted, false) >= 85) {
      return true;
    }
    if (window.__zaloWatchOpenConversation) {
      try {
        await window.__zaloWatchOpenConversation(wanted, (zaloId || '').toString().trim());
      } catch (e) {}
      await new Promise(function(r) { setTimeout(r, 850); });
    }
    var activeAfter = getActiveChatFullName();
    if (activeAfter && titlesMatch(activeAfter, wanted, false) >= 85) {
      return true;
    }
    postToFlutter({
      type: 'reply_sent',
      ok: false,
      error: 'target_mismatch',
      expected: wanted,
      actual: activeAfter || ''
    });
    return false;
  }

  window.__zaloWatchSendReply = async function(replyText, quoteId, quoteText, zaloId, targetName) {
    if (targetName) {
      var matched = await ensureActiveConversationMatches(targetName, zaloId || '');
      if (!matched) return false;
    }
    if (zaloId) {
      var okRam = await sendViaZaloChatController(zaloId, replyText, quoteText || '');
      if (okRam) return true;
    }
    return sendSingleReplyNow(replyText, quoteId || '', quoteText || '', null);
  };

  window.__zaloWatchRecentSentFiles = window.__zaloWatchRecentSentFiles || {};
  window.__zaloWatchSendFileBase64 = async function(zaloId, targetName, fileName, mimeType, base64Data) {
    try {
      var cleanName = (fileName || 'tailieu').toString().trim();
      var cleanMime = (mimeType || 'application/octet-stream').toString().trim();
      if (!base64Data) {
        postToFlutter({ type: 'file_sent', ok: false, fileName: cleanName, targetName: targetName || '', error: 'empty_data' });
        return false;
      }
      var dedupKey = ((targetName || '') + '||' + cleanName).toLowerCase();
      var nowTs = Date.now();
      if (window.__zaloWatchRecentSentFiles[dedupKey] && (nowTs - window.__zaloWatchRecentSentFiles[dedupKey]) < 30000) {
        postToFlutter({ type: 'file_sent', ok: true, fileName: cleanName, targetName: targetName || '', via: 'dedup_skip' });
        return true;
      }
      // Chờ tin nhắn chữ gửi xong hoàn toàn trước khi đính kèm file (tránh làm mất nội dung trong #richInput)
      var waitTries = 0;
      while (window.__zaloWatchIsSendingReply && waitTries < 32) {
        await new Promise(function(r) { setTimeout(r, 250); });
        waitTries++;
      }
      if (waitTries > 0) {
        await new Promise(function(r) { setTimeout(r, 600); });
      }
      window.__zaloWatchRecentSentFiles[dedupKey] = Date.now();
      var matchedFileTarget = await ensureActiveConversationMatches(targetName || '', zaloId || '');
      if (!matchedFileTarget) {
        postToFlutter({ type: 'file_sent', ok: false, fileName: cleanName, targetName: targetName || '', error: 'target_mismatch' });
        return false;
      }
      var binStr = atob(base64Data);
      var len = binStr.length;
      var bytes = new Uint8Array(len);
      for (var i = 0; i < len; i++) {
        bytes[i] = binStr.charCodeAt(i);
      }
      var fileObj = new File([bytes], cleanName, { type: cleanMime, lastModified: Date.now() });
      var dt = new DataTransfer();
      dt.items.add(fileObj);

      var triggered = false;
      var via = '';
      var isImage = cleanMime.indexOf('image/') === 0;

      // Strategy 1: native <input type="file"> in Zalo Web chat bar
      var fileInputs = Array.prototype.slice.call(document.querySelectorAll('input[type="file"]'));
      var chosenInput = null;
      for (var fi = 0; fi < fileInputs.length; fi++) {
        var inp = fileInputs[fi];
        var acc = (inp.getAttribute('accept') || '').toLowerCase();
        if (isImage && acc.indexOf('image') >= 0) {
          chosenInput = inp;
          break;
        }
        if (!isImage && (acc === '' || acc === '*' || acc === '*/*' || acc.indexOf('pdf') >= 0 || acc.indexOf('doc') >= 0)) {
          chosenInput = inp;
          break;
        }
      }
      if (!chosenInput && fileInputs.length > 0) {
        chosenInput = fileInputs[fileInputs.length - 1];
      }
      if (chosenInput) {
        try {
          chosenInput.files = dt.files;
          chosenInput.dispatchEvent(new Event('change', { bubbles: true }));
          triggered = true;
          via = 'file_input';
        } catch (e1) {}
      }

      // Strategy 2: Drag & Drop onto chat container
      if (!triggered) {
        var dropTarget = document.querySelector('#chatView, .chat-box-bar, #richInput, .chat-input-content');
        if (dropTarget) {
          try {
            ['dragenter', 'dragover', 'drop'].forEach(function(evName) {
              var ev = new DragEvent(evName, { bubbles: true, cancelable: true, dataTransfer: dt });
              dropTarget.dispatchEvent(ev);
            });
            triggered = true;
            via = 'drag_drop';
          } catch (e2) {}
        }
      }

      // Strategy 3: Paste onto #richInput
      if (!triggered) {
        var rich = document.querySelector('#richInput');
        if (rich) {
          try {
            var pev = new ClipboardEvent('paste', { bubbles: true, cancelable: true, clipboardData: dt });
            rich.dispatchEvent(pev);
            triggered = true;
            via = 'paste';
          } catch (e3) {}
        }
      }

      if (!triggered) {
        postToFlutter({ type: 'file_sent', ok: false, fileName: cleanName, targetName: targetName || '', error: 'no_upload_target' });
        return false;
      }

      // Click confirm/send button if Zalo Web displays a preview modal
      var clickedConfirm = false;
      for (var attempt = 0; attempt < 3; attempt++) {
        await new Promise(function(r) { setTimeout(r, 420); });
        var confirmBtn = document.querySelector(
          '.zl-modal [data-id="btn_Send"], .zl-modal [data-translate-title="STR_SEND"], [data-id="btn_Send_File"], .preview-send-btn'
        );
        if (!confirmBtn) {
          var modalBtns = document.querySelectorAll('.zl-modal button, .zl-modal .z--btn--fill--primary, [role="dialog"] button');
          for (var bi = 0; bi < modalBtns.length; bi++) {
            var bt = (modalBtns[bi].innerText || '').trim().toLowerCase();
            if (bt === 'gửi' || bt === 'send' || bt.indexOf('gửi ') === 0) {
              confirmBtn = modalBtns[bi];
              break;
            }
          }
        }
        if (confirmBtn) {
          confirmBtn.click();
          clickedConfirm = true;
          break;
        }
      }

      postToFlutter({
        type: 'file_sent',
        ok: true,
        fileName: cleanName,
        targetName: targetName || '',
        via: via + (clickedConfirm ? '+confirm' : '')
      });
      return true;
    } catch (e) {
      postToFlutter({
        type: 'file_sent',
        ok: false,
        fileName: fileName || '',
        targetName: targetName || '',
        error: e && e.message ? e.message : String(e)
      });
      return false;
    }
  };

  window.__zaloWatchSendReplyQueue = function(items) {
    if (!Array.isArray(items) || items.length === 0) return false;
    window.__zaloWatchIsSendingReply = true;
    var idx = 0;
    function finishQueue() {
      setTimeout(function() { window.__zaloWatchIsSendingReply = false; }, 500);
    }
    async function next() {
      if (idx >= items.length) {
        finishQueue();
        return;
      }
      var cur = items[idx++];
      var zid = (cur.zaloId || '').toString().trim();
      var tName = (cur.targetName || '').toString().trim();
      if (tName) {
        var matched = await ensureActiveConversationMatches(tName, zid);
        if (!matched) {
          if (idx < items.length) {
            setTimeout(next, 600);
          } else {
            finishQueue();
          }
          return;
        }
      }
      var wantDomQuote = !!(cur.quoteMessageId && findMessageBubbleForQuote(cur.quoteMessageId, cur.quoteMessageText || ''));
      if (zid && !wantDomQuote) {
        var sentRam = await sendViaZaloChatController(zid, cur.replyText || '', cur.quoteMessageText || '');
        if (sentRam) {
          if (idx < items.length) {
            setTimeout(next, 1600);
          } else {
            finishQueue();
          }
          return;
        }
      }
      sendSingleReplyNow(
        cur.replyText || '',
        cur.quoteMessageId || '',
        cur.quoteMessageText || '',
        function(ok) {
          if (idx < items.length) {
            setTimeout(next, ok ? 1400 : 1600);
          } else {
            finishQueue();
          }
        }
      );
    }
    next();
    return true;
  };

  function normalizeForMatch(s) {
    var out = normalizeTitle(s || '');
    if (out.normalize) {
      try { out = out.normalize('NFC'); } catch (e) {}
    }
    return out.replace(/\.{2,}$|…+$/g, '').trim().toLowerCase();
  }

  function foldVietnameseJs(s) {
    var out = normalizeForMatch(s);
    if (out.normalize) {
      try { out = out.normalize('NFD').replace(/[\u0300-\u036f]/g, ''); } catch (e) {}
    }
    return out.replace(/đ/g, 'd').replace(/[^a-z0-9\s()\-]/g, ' ').replace(/\s+/g, ' ').trim();
  }

  function titlesMatch(candidateTitle, wantedTitle, allowFuzzy) {
    var cNorm = normalizeForMatch(candidateTitle);
    var wNorm = normalizeForMatch(wantedTitle);
    if (!cNorm || !wNorm) return 0;
    if (cNorm === wNorm) return 100;
    var cFold = foldVietnameseJs(candidateTitle);
    var wFold = foldVietnameseJs(wantedTitle);
    if (cFold && wFold && cFold === wFold) return 95;
    // Khớp tiền tố khi Zalo Web cắt ngắn tên nhóm bằng "..." hoặc "…"
    var isTrunc = /(\.{2,}|…)\s*$/.test(candidateTitle || '') || /(\.{2,}|…)\s*$/.test(wantedTitle || '');
    if (isTrunc && cNorm.length >= 6 && wNorm.indexOf(cNorm) === 0) return 90;
    if (isTrunc && wNorm.length >= 6 && cNorm.indexOf(wNorm) === 0) return 90;
    if (cFold.length >= 8 && wFold.indexOf(cFold) === 0) return 85;
    if (wFold.length >= 8 && cFold.indexOf(wFold) === 0) return 85;
    if (allowFuzzy && cFold.length >= 5 && wFold.length >= 5) {
      if (cFold.indexOf(wFold) !== -1 || wFold.indexOf(cFold) !== -1) return 70;
    }
    return 0;
  }

  function clickZaloItem(el) {
    if (!el) return;
    try { el.scrollIntoView({ behavior: 'instant', block: 'center' }); } catch (e) {}
    try { el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true })); } catch (e) {}
    try { el.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true })); } catch (e) {}
    try { el.click(); } catch (e) {}
  }

  function findExactNodeInList(wanted, selector, allowFuzzy) {
    var items = Array.from(document.querySelectorAll(selector));
    var bestNode = null;
    var bestScore = 0;
    for (var i = 0; i < items.length; i++) {
      var el = items[i];
      if (!el || el.offsetParent === null) continue;
      var title = extractConversationTitle(el);
      if (!title) continue;
      var score = titlesMatch(title, wanted, !!allowFuzzy);
      if (score > bestScore) {
        bestScore = score;
        bestNode = el;
        if (score >= 100) break;
      }
    }
    return bestNode;
  }

  function clearZaloSearchBox(searchInput) {
    try {
      var closeBtn = document.querySelector(
        '[data-id="btn_Main_CloseSearch"], [data-id*="CloseSearch"], .search-close-btn, .fa-times-circle'
      );
      if (closeBtn) {
        closeBtn.click();
      } else if (searchInput) {
        setNativeInputValue(searchInput, '');
      }
    } catch (e) {}
  }

  // Mở hội thoại khớp CHÍNH XÁC TUYỆT ĐỐI (hỗ trợ cả danh sách đang hiện + tự tìm qua ô Tìm kiếm Zalo Web)
  function ensureHighlightStyle() {
    if (document.getElementById('zalo-watch-hl-style')) return;
    var st = document.createElement('style');
    st.id = 'zalo-watch-hl-style';
    st.textContent =
      '@keyframes zaloWatchPulse { 0% { box-shadow: 0 0 0 0 rgba(245,158,11,0.75); } 60% { box-shadow: 0 0 0 10px rgba(245,158,11,0); } 100% { box-shadow: 0 0 0 0 rgba(245,158,11,0); } } ' +
      '.zalo-watch-hl-target { position: relative !important; outline: 3px solid #F59E0B !important; outline-offset: 4px !important; border-radius: 12px !important; background-color: rgba(254, 243, 199, 0.55) !important; animation: zaloWatchPulse 1.4s ease-out 5 !important; transition: background-color 0.4s ease; } ' +
      '.zalo-watch-hl-badge { position: absolute; top: -22px; left: 6px; z-index: 9999; background: #F59E0B; color: #FFFFFF; font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 999px; box-shadow: 0 2px 6px rgba(0,0,0,0.2); pointer-events: none; white-space: nowrap; }';
    (document.head || document.documentElement).appendChild(st);
  }

  function buildSearchCandidates(snippets) {
    var out = [];
    var seen = {};
    function pushPart(s) {
      var clean = normalizeTitle(s || '').replace(/^["'“”↩]+|["'“”]+$/g, '').trim();
      if (clean.length < 3) return;
      var low = clean.toLowerCase();
      if (!seen[low]) {
        seen[low] = true;
        out.push(low);
      }
      if (low.length > 36) {
        var p36 = low.slice(0, 36).trim();
        if (p36.length >= 4 && !seen[p36]) {
          seen[p36] = true;
          out.push(p36);
        }
      }
    }
    (snippets || []).forEach(function(raw) {
      var txt = (raw || '').toString();
      txt.split('|').forEach(function(seg) {
        var s = seg.trim();
        if (!s) return;
        pushPart(s);
        var cIdx = s.indexOf(':');
        if (cIdx > 0 && cIdx < 45) {
          pushPart(s.slice(cIdx + 1));
        }
      });
    });
    return out;
  }

  window.__zaloWatchHighlightMessage = function(snippets) {
    try {
      ensureHighlightStyle();
      var candidates = buildSearchCandidates(snippets);
      if (candidates.length === 0) {
        postToFlutter({ type: 'highlight_result', ok: false });
        return false;
      }

      var attempts = 0;
      function tryFindAndHighlight() {
        attempts++;
        var prevB = document.querySelectorAll('.zalo-watch-hl-badge');
        prevB.forEach(function(el) { el.remove(); });
        var prevT = document.querySelectorAll('.zalo-watch-hl-target');
        prevT.forEach(function(el) { el.classList.remove('zalo-watch-hl-target'); });

        var nodes = Array.from(document.querySelectorAll(
          '[id^="bb_msg_"], [data-id^="div_ReceivedMsg_"], [data-id^="div_SentMsg_"], .chat-item'
        ));
        var matched = null;
        var bestScore = 0;

        for (var i = nodes.length - 1; i >= 0; i--) {
          var n = nodes[i];
          var txt = normalizeTitle(n.innerText || n.textContent || '').toLowerCase();
          if (!txt || txt.length < 2) continue;
          for (var c = 0; c < candidates.length; c++) {
            var cand = candidates[c];
            if (txt.indexOf(cand) !== -1) {
              matched = n;
              bestScore = 100;
              break;
            }
          }
          if (bestScore >= 100) break;
        }

        if (!matched && nodes.length > 0) {
          for (var j = nodes.length - 1; j >= 0; j--) {
            var n2 = nodes[j];
            var txt2 = normalizeTitle(n2.innerText || n2.textContent || '').toLowerCase();
            if (!txt2) continue;
            for (var c2 = 0; c2 < candidates.length; c2++) {
              var words = candidates[c2].split(' ').filter(function(w) { return w.length >= 2; });
              if (words.length < 2) continue;
              var hits = 0;
              for (var w = 0; w < words.length; w++) {
                if (txt2.indexOf(words[w]) !== -1) hits++;
              }
              var ratio = hits / words.length;
              if (ratio >= 0.65 && ratio > bestScore) {
                bestScore = ratio;
                matched = n2;
              }
            }
          }
        }

        if (matched) {
          var box = matched.querySelector('.card, .chat-message, [data-id^="div_ReceivedMsg_"], [data-id^="div_SentMsg_"]') || matched;
          box.scrollIntoView({ behavior: 'smooth', block: 'center' });
          box.classList.add('zalo-watch-hl-target');
          var badge = document.createElement('div');
          badge.className = 'zalo-watch-hl-badge';
          badge.textContent = '📍 Khu vực thông báo';
          box.appendChild(badge);
          setTimeout(function() {
            box.classList.remove('zalo-watch-hl-target');
            if (badge && badge.parentNode) badge.parentNode.removeChild(badge);
          }, 9000);
          postToFlutter({ type: 'highlight_result', ok: true });
          return true;
        }

        if (attempts < 5) {
          setTimeout(tryFindAndHighlight, 650);
          return false;
        }
        postToFlutter({ type: 'highlight_result', ok: false });
        return false;
      }

      tryFindAndHighlight();
      return true;
    } catch (e) {
      postToFlutter({ type: 'highlight_result', ok: false });
      return false;
    }
  };

  function findNodeByZaloId(zaloId, selector) {
    if (!zaloId) return null;
    try {
      var safeId = String(zaloId).replace(/"/g, '');
      var ava = document.querySelector('#conversationListId img[data-ava-uid="' + safeId + '"], #conversationListId [data-ava-uid="' + safeId + '"]');
      if (ava) {
        var row = ava.closest(selector);
        if (row && row.offsetParent !== null) return row;
      }
    } catch (e) {}
    return null;
  }

  window.__zaloWatchOpenConversation = async function(targetName, zaloId) {
    try {
      var wanted = normalizeTitle(targetName);
      var wantedId = (zaloId || '').toString().trim();
      if (!wanted && !wantedId) return false;

      var listSelector = '.conv-item, [data-id^="div_Tab_"], #conversationListId [role="listitem"], [id^="conv-item"], .msg-item';
      var searchInputSelector = '#contact-search-input, input[data-id="txt_Main_Search"], input[placeholder*="Tìm kiếm"], input[placeholder*="Search"], .search-input input';

      // Bước 0: Đợi Zalo Web tải xong danh sách hội thoại / ô tìm kiếm (tối đa 8 giây) & tự bấm Kích hoạt nếu có
      for (var waitTry = 0; waitTry < 16; waitTry++) {
        tryAutoClickActivateDialog();
        var activeNow = getActiveChatFullName();
        if (activeNow && titlesMatch(activeNow, wanted, false) >= 85) {
          postToFlutter({ type: 'open_result', ok: true, targetName: wanted, via: 'already_open' });
          return true;
        }
        if (document.querySelector(listSelector) || document.querySelector(searchInputSelector)) {
          break;
        }
        await new Promise(function(r) { setTimeout(r, 500); });
      }

      // Bước 1: Ưu tiên khớp theo zaloId (data-ava-uid) rồi mới khớp theo tên
      var chosen = findNodeByZaloId(wantedId, listSelector) || findExactNodeInList(wanted, listSelector, false);
      if (chosen) {
        window.__zaloWatchSwitchingUntil = Date.now() + 1800;
        clickZaloItem(chosen);
        postToFlutter({ type: 'open_result', ok: true, targetName: wanted, via: 'list' });
        return true;
      }

      // Bước 2: Nếu màn hình hẹp đang mở 1 cuộc chat khác -> bấm nút Quay lại để hiện danh sách + ô tìm kiếm
      var backBtn = document.querySelector(
        '[data-id="btn_ChatHeader_Back"], .header-back-btn, [class*="back-btn"], .fa-angle-left'
      );
      if (backBtn) {
        backBtn.click();
        await new Promise(function(r) { setTimeout(r, 500); });
        chosen = findExactNodeInList(wanted, listSelector, false);
        if (chosen) {
          clickZaloItem(chosen);
          postToFlutter({ type: 'open_result', ok: true, targetName: wanted, via: 'list' });
          return true;
        }
      }

      // Bước 3: Dùng ô Tìm kiếm của Zalo Web để tìm nhóm/người dùng bị ẩn khỏi danh sách ảo
      var searchInput = document.querySelector(searchInputSelector);
      if (searchInput) {
        window.__zaloWatchAllowFocus = true;
        searchInput.click();
        searchInput.focus();
        setNativeInputValue(searchInput, wanted);
        try {
          searchInput.dispatchEvent(new InputEvent('input', { bubbles: true, data: wanted, inputType: 'insertText' }));
        } catch (e) {}

        var searchResultSelector =
          '[data-id^="div_SearchResult_"], [data-id^="div_GlobalSearch_"], .global-search-item, .search-result-item, #search-result-container [role="listitem"], [id*="search-result"] [role="listitem"], [class*="search-item"], [class*="contact-item"], .conv-item';

        for (var sTry = 0; sTry < 6; sTry++) {
          await new Promise(function(r) { setTimeout(r, 450); });
          chosen = findExactNodeInList(wanted, searchResultSelector, sTry >= 3);
          if (chosen) {
            window.__zaloWatchSwitchingUntil = Date.now() + 1800;
            clickZaloItem(chosen);
            setTimeout(function() {
              clearZaloSearchBox(searchInput);
              window.__zaloWatchAllowFocus = false;
            }, 350);
            postToFlutter({ type: 'open_result', ok: true, targetName: wanted, via: 'search' });
            return true;
          }
        }
        clearZaloSearchBox(searchInput);
        window.__zaloWatchAllowFocus = false;
      }

      postToFlutter({ type: 'open_result', ok: false, targetName: wanted });
      return false;
    } catch (e) {
      window.__zaloWatchAllowFocus = false;
      postToFlutter({ type: 'error', message: 'openConversation: ' + e.message });
      return false;
    }
  };

  window.__zaloWatchVerifyFileLocations = async function(fileNames, monitoredList) {
    var out = {};
    try {
      var names = Array.isArray(fileNames) ? fileNames : [];
      var wantedMap = {};
      for (var n = 0; n < names.length; n++) {
        var clean = String(names[n] || '').trim().toLowerCase();
        if (clean) {
          wantedMap[clean] = true;
          out[clean] = [];
        }
      }
      if (Object.keys(wantedMap).length === 0 || !Array.isArray(monitoredList) || monitoredList.length === 0) {
        postToFlutter({ type: 'file_locations_verified', ok: true, results: out });
        return out;
      }
      var mgrs = getZaloWebpackManagers();
      var convMgr = mgrs ? mgrs.convMgr : null;
      var friendMgr = mgrs ? mgrs.friendMgr : null;
      var myUid = mgrs ? resolveMyZaloUid(mgrs) : '';
      if (!convMgr || typeof convMgr.getAllMessagesOfConversation !== 'function') {
        postToFlutter({ type: 'file_locations_verified', ok: false, error: 'no_conv_mgr', results: out });
        return out;
      }
      var maxTargets = Math.min(monitoredList.length, 40);
      for (var i = 0; i < maxTargets; i++) {
        var item = monitoredList[i];
        if (!item || !item.zaloId || !item.name) continue;
        var zid = String(item.zaloId).trim();
        var tName = normalizeTitle(item.name);
        var isGrp = !!item.isGroup;
        var rawMsgs = null;
        try {
          rawMsgs = await convMgr.getAllMessagesOfConversation(zid);
        } catch (e) {
          continue;
        }
        var mArrRaw = Array.isArray(rawMsgs) ? rawMsgs : Object.keys(rawMsgs || {}).map(function(k) { return rawMsgs[k]; });
        var mArr = mArrRaw.filter(function(m) { return messageBelongsToConversation(m, zid, isGrp, myUid); });
        for (var j = 0; j < mArr.length; j++) {
          var m = mArr[j];
          if (!m || typeof m !== 'object') continue;
          var parsed = parseZaloRamMessageTextAndAtts(m);
          if (!parsed.attachments || parsed.attachments.length === 0) continue;
          for (var a = 0; a < parsed.attachments.length; a++) {
            var attName = String((parsed.attachments[a] && parsed.attachments[a].name) || '').trim().toLowerCase();
            if (!attName || !wantedMap[attName]) continue;
            var fromUid = String(m.fromUid || m.uidFrom || '').trim();
            var senderName = normalizeTitle(m.dName || '');
            if (!senderName && fromUid && friendMgr && typeof friendMgr.getDName === 'function') {
              try { senderName = normalizeTitle(friendMgr.getDName(fromUid) || ''); } catch (e) {}
            }
            var sentAtMs = Number(m.localDttm || m.sendDttm || m.serverTime || 0);
            var existing = out[attName];
            var dup = existing.some(function(x) { return String(x.targetName || '').toLowerCase() === tName.toLowerCase(); });
            if (!dup) {
              existing.push({
                targetName: tName,
                zaloId: zid,
                sender: senderName || '',
                sentAtMs: sentAtMs,
                msgId: String(m.msgId || m.cliMsgId || '')
              });
            }
          }
        }
      }
      postToFlutter({ type: 'file_locations_verified', ok: true, results: out });
      return out;
    } catch (e) {
      postToFlutter({ type: 'file_locations_verified', ok: false, error: (e && e.message) ? e.message : 'failed', results: out });
      return out;
    }
  };

  // Theo dõi DOM theo thời gian thực (debounce 1.5s) để phát hiện tin mới gần như tức thời
  var convDebounceTimer = null;
  var chatDebounceTimer = null;
  function attachRealtimeObservers() {
    if (window.__zaloWatchObserversAttached) return;
    if (!document.body) return;
    window.__zaloWatchObserversAttached = true;
    try {
      var obs = new MutationObserver(function(mutations) {
        tryAutoClickActivateDialog();
        var sawChat = false;
        var sawConv = false;
        for (var i = 0; i < mutations.length; i++) {
          var t = mutations[i].target;
          if (!t || !t.closest) continue;
          if (!sawChat && (t.closest('#messageViewContainer, .message-view, [id^="bb_msg_"]'))) {
            sawChat = true;
          }
          if (!sawConv && (t.closest('#conversationListId, .conv-item, [data-id^="div_Tab_"]'))) {
            sawConv = true;
          }
          if (sawChat && sawConv) break;
        }
        if (sawChat) {
          clearTimeout(chatDebounceTimer);
          chatDebounceTimer = setTimeout(function() {
            window.__zaloWatchScanActiveChat();
          }, 1500);
        }
        if (sawConv) {
          clearTimeout(convDebounceTimer);
          var waitMs = window.__zaloWatchFoundConvs ? 1200 : 350;
          convDebounceTimer = setTimeout(function() {
            var count = window.__zaloWatchScanConversations();
            if (count > 0) window.__zaloWatchFoundConvs = true;
          }, waitMs);
        }
      });
      obs.observe(document.body, { childList: true, subtree: true, characterData: true });
    } catch (e) {}
  }
  tryAutoClickActivateDialog();
  attachRealtimeObservers();
})();
''';

  static String buildFetchFileCall({
    required String url,
    required String fileName,
    required String targetName,
    required String sender,
  }) {
    return 'window.__zaloWatchFetchFileBase64(${jsonEncode(url)}, ${jsonEncode(fileName)}, ${jsonEncode(targetName)}, ${jsonEncode(sender)});';
  }

  static String buildClickFileDownloadCall(String fileName) {
    return 'window.__zaloWatchClickFileDownload(${jsonEncode(fileName)});';
  }

  static String buildSendReplyCall(
    String replyText, {
    String quoteMessageId = '',
    String quoteMessageText = '',
    String zaloId = '',
  }) {
    return 'window.__zaloWatchSendReply(${jsonEncode(replyText)}, ${jsonEncode(quoteMessageId)}, ${jsonEncode(quoteMessageText)}, ${jsonEncode(zaloId)});';
  }

  static String buildSendRepliesQueueCall(List<Map<String, String>> items) {
    return 'window.__zaloWatchSendReplyQueue(${jsonEncode(items)});';
  }

  static String buildSendFileCall({
    required String zaloId,
    required String targetName,
    required String fileName,
    required String mimeType,
    required String base64Data,
  }) {
    return 'window.__zaloWatchSendFileBase64(${jsonEncode(zaloId)}, ${jsonEncode(targetName)}, ${jsonEncode(fileName)}, ${jsonEncode(mimeType)}, ${jsonEncode(base64Data)});';
  }

  static String buildOpenConversationCall(String targetName, {String zaloId = ''}) {
    return 'window.__zaloWatchOpenConversation(${jsonEncode(targetName)}, ${jsonEncode(zaloId)});';
  }

  static String buildRefreshAvatarCall({
    required String zaloId,
    required bool isGroup,
    required String targetName,
  }) {
    return 'window.__zaloWatchRefreshAvatarById(${jsonEncode(zaloId)}, $isGroup, ${jsonEncode(targetName)});';
  }

  static String buildScanMonitoredBackgroundCall(
    List<Map<String, dynamic>> monitoredTargets,
  ) {
    return 'window.__zaloWatchScanMonitoredInBackground(${jsonEncode(monitoredTargets)});';
  }

  static String buildBackfillMonitoredHistoryCall(
    List<Map<String, dynamic>> monitoredTargets, {
    int maxPerGroup = 150,
  }) {
    return 'window.__zaloWatchBackfillMonitoredHistory(${jsonEncode(monitoredTargets)}, $maxPerGroup);';
  }

  static String buildHighlightMessageCall(List<String> snippets) {
    return 'window.__zaloWatchHighlightMessage(${jsonEncode(snippets)});';
  }

  static String buildCollectHistoryForLearnCall(String targetName) {
    return 'window.__zaloWatchCollectChatHistoryForLearn(${jsonEncode(targetName)});';
  }

  static String buildVerifyFileLocationsCall(
    List<String> fileNames,
    List<Map<String, dynamic>> monitoredTargets,
  ) {
    return 'window.__zaloWatchVerifyFileLocations(${jsonEncode(fileNames)}, ${jsonEncode(monitoredTargets)});';
  }
}
