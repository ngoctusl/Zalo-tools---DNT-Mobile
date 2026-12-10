import 'dart:convert';

class ZaloJsBridge {
  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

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

  function detectAdminRole(node) {
    if (!node) return { isAdmin: false, role: '' };
    try {
      var scope = node.closest('.chat-item') || node;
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
      // Kiểm tra badge chìa khóa trên avatar trong Zalo Web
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
      '.conv-item-title__name, [data-id="lbl_Conv_Name"], .conv-name, .conv-item-title .truncate, [class*="conv-name"]'
    );
    if (titleEl) {
      var direct = normalizeTitle(titleEl.getAttribute('title') || titleEl.innerText || titleEl.textContent || '');
      if (direct) return direct;
    }
    var fallback = el.querySelector('.truncate, [class*="title"]');
    return fallback ? normalizeTitle(fallback.getAttribute('title') || fallback.innerText || fallback.textContent || '') : '';
  }

  window.__zaloWatchScanConversations = function() {
    try {
      var items = document.querySelectorAll('.conv-item, [data-id^="div_Tab_"], #conversationListId [role="listitem"]');
      var results = [];
      var seen = {};
      items.forEach(function(el) {
        var name = extractConversationTitle(el);
        if (!name) return;
        var key = name.toLowerCase();
        if (seen[key]) return;
        seen[key] = true;

        var msgEl = el.querySelector('.conv-item-body__main, .conv-message, [class*="last-msg"], [class*="preview"]');
        var preview = msgEl ? normalizeTitle(msgEl.innerText || '') : '';

        var badgeEl = el.querySelector('.conv-unread, .unread-count, [class*="badge"]');
        var unread = badgeEl ? parseInt((badgeEl.innerText || '0').replace(/\D/g, ''), 10) || 0 : 0;

        var isGroup = !!el.querySelector('[class*="group"], .fa-users, [data-id*="Group"]') || name.indexOf(',') !== -1;

        results.push({
          id: name,
          name: name,
          isGroup: isGroup,
          lastMessagePreview: preview,
          unreadCount: unread
        });
      });

      postToFlutter({ type: 'conversations', items: results });
      return results.length;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'scanConversations: ' + e.message });
      return 0;
    }
  };

  window.__zaloWatchScanActiveChat = function() {
    try {
      var headerEl = document.querySelector(
        '[data-id="lbl_ChatHeader_Title"], #header .header-title, header .truncate, .chat-header-title, .header__title'
      );
      var targetName = headerEl ? normalizeTitle(headerEl.getAttribute('title') || headerEl.innerText || '') : '';
      if (!targetName) {
        postToFlutter({ type: 'active_chat', targetName: '', messages: [] });
        return 0;
      }

      var msgNodes = document.querySelectorAll(
        '[id^="bb_msg_"], .chat-item, [data-id^="div_ReceivedMsg_"], [data-id^="div_SentMsg_"]'
      );
      var messages = [];
      var startIdx = Math.max(0, msgNodes.length - 30);
      var lastSender = '';
      var lastIsAdmin = false;
      var lastRole = '';

      for (var i = startIdx; i < msgNodes.length; i++) {
        var node = msgNodes[i];
        var msgId = node.id || ('msg_' + i + '_' + (node.innerText || '').slice(0, 24));
        var isSelf = node.classList.contains('me') ||
                     (node.getAttribute('data-id') || '').indexOf('SentMsg') !== -1 ||
                     !!node.closest('.me');

        var senderEl = node.querySelector('.message-sender-name, .chat-sender, [class*="sender-name"]');
        var rawSender = senderEl ? normalizeTitle(senderEl.innerText || '') : '';
        var roleInfo = detectAdminRole(node);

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

        // Chỉ lấy đúng HH:mm, tránh match nhầm container lớn chứa chữ "time"
        var timeEl = node.querySelector('.card-send-time__sendTime, .chat-time, span[class*="sendTime"], [data-id*="Time"]');
        var timeLabel = timeEl ? extractTimeHHMM(timeEl.innerText || timeEl.textContent || '') : '';
        if (!timeLabel) {
          timeLabel = extractTimeHHMM(node.innerText || '');
        }

        var textEl = node.querySelector('.text, .card--text, [data-id="div_ReceivedMsg_Text"], [data-id="div_SentMsg_Text"]');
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
            attachments: attachments
          });
        }
      }

      postToFlutter({
        type: 'active_chat',
        targetName: targetName,
        messages: messages
      });
      return messages.length;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'scanActiveChat: ' + e.message });
      return 0;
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
      var res = await fetch(fileUrl, { credentials: 'include' });
      var blob = await res.blob();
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
      postToFlutter({ type: 'error', message: 'fetchFile: ' + e.message });
    }
  };

  window.__zaloWatchSendReply = function(replyText) {
    try {
      var input = document.querySelector('#richInput, div[contenteditable="true"][id*="input"], div[contenteditable="true"]');
      if (!input) {
        postToFlutter({ type: 'error', message: 'Không tìm thấy ô nhập tin nhắn Zalo Web.' });
        return false;
      }
      input.focus();
      document.execCommand('selectAll', false, null);
      document.execCommand('insertText', false, replyText);

      setTimeout(function() {
        var sendBtn = document.querySelector(
          '[data-id="btn_Send_Msg"], .send-btn-chatbar, button[title*="Gửi"], .fa-send-o, .z-send-btn'
        );
        if (sendBtn) {
          sendBtn.click();
        } else {
          var enterEvt = new KeyboardEvent('keydown', {
            bubbles: true, cancelable: true, keyCode: 13, which: 13, key: 'Enter'
          });
          input.dispatchEvent(enterEvt);
        }
        postToFlutter({ type: 'reply_sent', text: replyText });
      }, 180);
      return true;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'sendReply: ' + e.message });
      return false;
    }
  };

  // Mở hội thoại khớp CHÍNH XÁC TUYỆT ĐỐI theo tiêu đề nhóm/người dùng (không dùng indexOf/includes)
  window.__zaloWatchOpenConversation = function(targetName) {
    try {
      var wanted = normalizeTitle(targetName);
      if (!wanted) return false;
      var wantedLower = wanted.toLowerCase();
      var items = Array.from(
        document.querySelectorAll('.conv-item, [data-id^="div_Tab_"], #conversationListId [role="listitem"]')
      );

      var exactNode = null;
      var caseInsensitiveNode = null;

      for (var i = 0; i < items.length; i++) {
        var el = items[i];
        var title = extractConversationTitle(el);
        if (!title) continue;
        if (title === wanted) {
          exactNode = el;
          break;
        }
        if (!caseInsensitiveNode && title.toLowerCase() === wantedLower) {
          caseInsensitiveNode = el;
        }
      }

      var chosen = exactNode || caseInsensitiveNode;
      if (chosen) {
        chosen.scrollIntoView({ behavior: 'instant', block: 'center' });
        chosen.click();
        postToFlutter({ type: 'open_result', ok: true, targetName: wanted });
        return true;
      }

      postToFlutter({ type: 'open_result', ok: false, targetName: wanted });
      return false;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'openConversation: ' + e.message });
      return false;
    }
  };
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

  static String buildSendReplyCall(String replyText) {
    return 'window.__zaloWatchSendReply(${jsonEncode(replyText)});';
  }

  static String buildOpenConversationCall(String targetName) {
    return 'window.__zaloWatchOpenConversation(${jsonEncode(targetName)});';
  }
}
