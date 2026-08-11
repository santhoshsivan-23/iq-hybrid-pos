/**
 * Admin Panel landing page.
 *
 * Where an Admin arrives after signing in. It answers "what is in this
 * business" in four numbers and offers the way into each module — Terminal
 * Management is one of those now rather than the whole portal.
 *
 * Every count comes from the list endpoint the module itself uses, so a figure
 * here can never disagree with the page it links to.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;

  var user = Portal.initPage('dashboard');
  if (!user) return;

  var MODULES = [
    {
      title: 'Category Management',
      body: 'Create and edit the categories products are filed under. The same '
        + 'categories the POS shows.',
      href: 'categories.html',
      action: 'Open categories',
    },
    {
      title: 'Product Inventory',
      body: 'Add normal, combo and modifier products one at a time, or in bulk. '
        + 'Available in the POS immediately.',
      href: 'products.html',
      action: 'Open inventory',
    },
    {
      title: 'Terminal Management',
      body: 'One Primary terminal handles printing and live orders; Sub '
        + 'terminals create them.',
      href: 'terminals.html',
      action: 'Open terminals',
    },
    {
      title: 'Users',
      body: 'Staff accounts for this business, and who may reach this panel.',
      href: 'users.html',
      action: 'Open users',
    },
  ];

  function renderModules() {
    document.getElementById('module-grid').innerHTML = MODULES.map(function (m) {
      return (
        '<a class="module-card" href="' + m.href + '">' +
          '<div class="module-title">' + escapeHtml(m.title) + '</div>' +
          '<div class="module-body">' + escapeHtml(m.body) + '</div>' +
          '<div class="module-action">' + escapeHtml(m.action) + '</div>' +
        '</a>'
      );
    }).join('');
  }

  function setStat(id, value) {
    document.getElementById(id).textContent = value;
  }

  /**
   * Each count is fetched on its own and failures are swallowed per card.
   *
   * One endpoint being down should cost its own number, not the page: a
   * dashboard that renders three figures and a dash is still useful, and an
   * error screen instead of the module links is not.
   */
  function loadCounts() {
    // limit=1 — only the pagination total is wanted, not the rows.
    Api.get('/api/categories?page=1&limit=1')
      .then(function (payload) {
        setStat('stat-categories', payload.pagination ? payload.pagination.total : '—');
      })
      .catch(function () { setStat('stat-categories', '—'); });

    Api.get('/api/products?page=1&limit=1')
      .then(function (payload) {
        setStat('stat-products', payload.pagination ? payload.pagination.total : '—');
      })
      .catch(function () { setStat('stat-products', '—'); });

    Api.get('/api/terminals')
      .then(function (payload) {
        setStat('stat-terminals', (payload.terminals || []).length);
      })
      .catch(function () { setStat('stat-terminals', '—'); });

    Api.get('/api/users')
      .then(function (payload) {
        setStat('stat-users', (payload.users || []).length);
      })
      .catch(function () { setStat('stat-users', '—'); });
  }

  document.getElementById('welcome').textContent =
    'Signed in as ' + user.username + ' · Business ' + user.business_id;

  renderModules();
  loadCounts();
})();
