import React, { useEffect, useState } from 'react';
import { FiArrowLeft, FiCreditCard, FiDollarSign, FiPhone, FiRefreshCw, FiSearch } from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import { AdminPagination, useAdminFeedback } from '../adminUi';
import './CustomersPage.css';

function formatCurrencyIN(amount) {
  const val = parseFloat(amount || 0);
  return `₹${val.toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
}

function formatDateTimeIN(isoString) {
  if (!isoString) return '—';
  try {
    return new Date(isoString).toLocaleDateString('en-IN', {
      year: 'numeric',
      month: 'short',
      day: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
      hour12: true,
    });
  } catch {
    return String(isoString);
  }
}

export default function CustomerCreditsPage({ onNavigate }) {
  const { toast } = useAdminFeedback();
  const { version: locVersion } = useAdminLocation();

  const [search, setSearch] = useState(() => {
    try {
      return new URLSearchParams(window.location.search).get('search') || '';
    } catch {
      return '';
    }
  });
  const [page, setPage] = useState(1);
  const [list, setList] = useState([]);
  const [total, setTotal] = useState(0);
  const [totalAmount, setTotalAmount] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [loading, setLoading] = useState(true);
  const limit = 20;

  const loadTransactions = async (targetPage = page, targetSearch = search) => {
    setLoading(true);
    try {
      let url = `/api/customers/credits/transactions?page=${targetPage}&limit=${limit}`;
      if (targetSearch.trim()) url += `&search=${encodeURIComponent(targetSearch.trim())}`;
      const res = await AdminApi.get(url);
      setList(res.transactions || []);
      const pg = res.pagination || {};
      setTotal(pg.total !== undefined ? pg.total : (res.transactions || []).length);
      setTotalPages(pg.totalPages || 1);
      const sm = res.summary || {};
      setTotalAmount(sm.total_credit_amount !== undefined ? sm.total_credit_amount : 0);
    } catch (err) {
      toast(err.message || 'Failed to fetch customer credit records.', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    const t = setTimeout(() => {
      loadTransactions(page, search);
    }, 250);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [page, search, locVersion]);

  return (
    <div className="cus-page">
      <header className="cus-header">
        <div className="cus-header-left">
          <div className="cus-header-icon">
            <FiCreditCard />
          </div>
          <div>
            <h1>Customer Credit Transactions</h1>
            <p>Track all wallet top-up deposits and customer credit balance adjustments.</p>
          </div>
        </div>
        <div className="cus-credits-actions" style={{ display: 'flex', gap: 10 }}>
          <button type="button" className="adm-btn adm-btn-secondary" onClick={() => onNavigate('customers')}>
            <FiArrowLeft /> Back to Customers
          </button>
          <button
            type="button"
            className="adm-btn adm-btn-primary"
            onClick={() => loadTransactions(page, search)}
          >
            <FiRefreshCw /> Refresh
          </button>
        </div>
      </header>

      <section className="cus-stats-grid" style={{ gridTemplateColumns: 'repeat(2, 1fr)' }}>
        <div className="cus-stat-card">
          <div>
            <p>Total Credit Transactions</p>
            <h2>{total.toLocaleString('en-IN')}</h2>
          </div>
          <div className="cus-stat-icon green">
            <FiCreditCard />
          </div>
        </div>
        <div className="cus-stat-card">
          <div>
            <p>Total Top-Up Value</p>
            <h2 style={{ color: '#15933e' }}>{formatCurrencyIN(totalAmount)}</h2>
          </div>
          <div className="cus-stat-icon blue">
            <FiDollarSign />
          </div>
        </div>
      </section>

      <section className="cus-card">
        <div className="cus-card-header">
          <div className="cus-card-header-left">
            <div className="cus-section-icon">
              <FiCreditCard />
            </div>
            <h2>Top-Up History</h2>
          </div>
          <div className="cus-search-wrap">
            <FiSearch />
            <input
              type="text"
              className="cus-search-input"
              placeholder="Search customer name or phone..."
              value={search}
              onChange={(e) => {
                setSearch(e.target.value);
                setPage(1);
              }}
            />
          </div>
        </div>

        <div className="cus-table-wrap">
          {loading ? (
            <div style={{ padding: 36, textAlign: 'center', color: '#64748b' }}>
              Loading credit top-up transactions…
            </div>
          ) : !list.length ? (
            <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
              <strong>No credit top-up transactions found</strong>
              <p style={{ marginTop: 4, fontSize: 13 }}>
                {search
                  ? 'No transactions matched your search query. Try clearing the filter.'
                  : 'Customer credit top-up transactions performed via the POS will appear here.'}
              </p>
            </div>
          ) : (
            <table className="cus-table">
              <thead>
                <tr>
                  <th>Customer Name</th>
                  <th>Phone Number</th>
                  <th>Credit Amount</th>
                  <th>Payment Method</th>
                  <th>Transaction Date</th>
                </tr>
              </thead>
              <tbody>
                {list.map((item, idx) => {
                  const customerName = item.customer_name || `Customer #${item.customer_id}`;
                  const creditAmount = formatCurrencyIN(
                    item.credit_amount !== undefined ? item.credit_amount : item.amount,
                  );
                  const method = String(item.payment_method || 'Cash');
                  const ml = method.toLowerCase();
                  const methodCls = ml.includes('card')
                    ? 'cus-method-card'
                    : ml.includes('upi') || ml.includes('qr')
                    ? 'cus-method-upi'
                    : 'cus-method-cash';
                  return (
                    <tr key={item.id || idx}>
                      <td>
                        <strong style={{ color: '#111827', fontSize: 14 }}>{customerName}</strong>
                        <div style={{ fontSize: 11.5, color: '#64748b' }}>
                          ID: #{item.customer_id}
                          {item.location_name || item.location_id
                            ? ` · ${item.location_name || `Loc #${item.location_id}`}`
                            : ''}
                        </div>
                      </td>
                      <td>
                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                          <FiPhone size={12} color="#15933e" /> {item.customer_phone || '—'}
                        </span>
                      </td>
                      <td>
                        <span className="adm-badge adm-badge-green">+{creditAmount}</span>
                      </td>
                      <td>
                        <span className={`cus-method-badge ${methodCls}`}>{method}</span>
                      </td>
                      <td>
                        <span style={{ color: '#64748b', fontSize: 12.5 }}>
                          {formatDateTimeIN(item.created_at)}
                        </span>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}
        </div>

        <AdminPagination
          page={page}
          totalPages={totalPages}
          total={total}
          limit={limit}
          label="records (20 per page)"
          onPageChange={setPage}
        />
      </section>
    </div>
  );
}
