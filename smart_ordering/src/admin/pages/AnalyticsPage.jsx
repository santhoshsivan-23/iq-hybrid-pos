import React, { useState, useEffect, useCallback } from 'react';
import {
  FiBarChart2,
  FiCalendar,
  FiSearch,
  FiCheck,
  FiClock,
  FiX,
  FiTrendingUp,
  FiBox,
  FiFolder,
  FiCreditCard,
  FiShoppingBag,
  FiArrowRight,
  FiAward,
} from 'react-icons/fi';
import { MdOutlineTableRestaurant } from 'react-icons/md';
import { AdminApi, useAdminLocation } from '../adminApi';
import { AdminDatePicker, formatMoneyIN, useAdminFeedback } from '../adminUi';
import './AnalyticsPage.css';

function formatYMD(d) {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function formatShortDate(str) {
  if (!str) return '—';
  const d = new Date(str);
  if (Number.isNaN(d.getTime())) return str;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return `${months[d.getMonth()]} ${d.getDate()}`;
}

export default function AnalyticsPage() {
  const { toast } = useAdminFeedback();
  const { version: locVersion } = useAdminLocation();

  const [startDate, setStartDate] = useState(() => {
    const end = new Date();
    const start = new Date(end);
    start.setDate(end.getDate() - 6);
    return formatYMD(start);
  });
  const [endDate, setEndDate] = useState(() => formatYMD(new Date()));
  const [activeTab, setActiveTab] = useState('overview');

  const [overviewData, setOverviewData] = useState(null);
  const [productData, setProductData] = useState(null);
  const [categoryData, setCategoryData] = useState(null);
  const [windowStartIndex, setWindowStartIndex] = useState(0);

  const loadTabData = useCallback(
    async (tab = activeTab, s = startDate, e = endDate) => {
      try {
        if (tab === 'overview') {
          const res = await AdminApi.get(
            `/api/analytics?start_date=${encodeURIComponent(s)}&end_date=${encodeURIComponent(e)}`
          );
          setOverviewData(res);
          const daily = res.daily_data || [];
          setWindowStartIndex(daily.length <= 7 ? 0 : daily.length - 7);
        } else if (tab === 'productAnalysis') {
          const res = await AdminApi.get(
            `/api/analytics/product-analysis?from_date=${encodeURIComponent(s)}&to_date=${encodeURIComponent(e)}`
          );
          setProductData(res);
        } else if (tab === 'categoryAnalysis') {
          const res = await AdminApi.get(
            `/api/analytics/category-analysis?from_date=${encodeURIComponent(s)}&to_date=${encodeURIComponent(e)}`
          );
          setCategoryData(res);
        }
      } catch (err) {
        toast(err.message || 'Failed to load analytics.', 'error');
      }
    },
    [activeTab, startDate, endDate, toast]
  );

  useEffect(() => {
    loadTabData(activeTab, startDate, endDate);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeTab, locVersion]);

  const stats = overviewData?.stats || {};
  const allDaily = overviewData?.daily_data || [];
  const payments = overviewData?.payment_breakdown || {};
  const orderTypes = overviewData?.order_type_breakdown || {};

  const netSales = stats.net_sales !== undefined ? stats.net_sales : stats.total_revenue || 0;
  const revenueGrowth = parseFloat(stats.revenue_growth) || 0;
  const ordersGrowth = parseFloat(stats.orders_growth) || 0;

  const endIdx = Math.min(windowStartIndex + 7, allDaily.length);
  const chartSlice = allDaily.slice(windowStartIndex, endIdx);
  while (chartSlice.length < 7) {
    chartSlice.push({ day: '—', formatted_date: '—', revenue: 0, total_orders: 0 });
  }
  const maxRevenue = Math.max(
    1000,
    ...chartSlice.map((d) => parseFloat(d.revenue) || 0)
  );

  const paymentKeys = Object.keys(payments);
  const totalPaymentAmt = paymentKeys.reduce(
    (s, k) => s + (parseFloat(payments[k].total_amount) || 0),
    0
  );

  const dineInRev = parseFloat(orderTypes.DineIn?.revenue) || 0;
  const quickSaleRev = parseFloat(orderTypes.QuickSale?.revenue) || 0;
  const totalTypeRev = dineInRev + quickSaleRev;

  return (
    <div className="analytics-page">
      <header className="an-header">
        <div className="an-header-title">
          <div className="an-header-icon">
            <FiBarChart2 />
          </div>
          <div>
            <h1>Analytics Dashboard</h1>
            <p>Monitor your restaurant&apos;s performance and growth metrics.</p>
          </div>
        </div>

        <div className="an-header-actions">
          <div className="an-date-filter">
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5, fontWeight: 700, color: '#475569' }}>
              <FiCalendar /> Range:
            </span>
            <div style={{ width: 148 }}>
              <AdminDatePicker
                size="sm"
                value={startDate}
                selectsStart
                startDate={startDate}
                endDate={endDate}
                maxDate={endDate || undefined}
                placeholder="Start date"
                onChange={setStartDate}
              />
            </div>
            <span style={{ color: '#94a3b8', fontWeight: 700 }}>–</span>
            <div style={{ width: 148 }}>
              <AdminDatePicker
                size="sm"
                value={endDate}
                selectsEnd
                startDate={startDate}
                endDate={endDate}
                minDate={startDate || undefined}
                placeholder="End date"
                onChange={setEndDate}
              />
            </div>
          </div>

          <button
            type="button"
            className="an-apply-btn"
            onClick={() => loadTabData(activeTab, startDate, endDate)}
          >
            <FiSearch /> Apply Filter
          </button>
        </div>
      </header>

      <nav className="an-tabs">
        <button
          type="button"
          className={`an-tab ${activeTab === 'overview' ? 'active' : ''}`}
          onClick={() => setActiveTab('overview')}
        >
          <FiBarChart2 /> Overview
        </button>
        <button
          type="button"
          className={`an-tab ${activeTab === 'productAnalysis' ? 'active' : ''}`}
          onClick={() => setActiveTab('productAnalysis')}
        >
          <FiBox /> Product Analysis
        </button>
        <button
          type="button"
          className={`an-tab ${activeTab === 'categoryAnalysis' ? 'active' : ''}`}
          onClick={() => setActiveTab('categoryAnalysis')}
        >
          <FiFolder /> Category Analysis
        </button>
      </nav>

      {activeTab === 'overview' && (
        <>
          <section className="an-stats-grid">
            <div className="an-stat-card green">
              <div className="an-stat-left">
                <div className="an-stat-icon">
                  <FiBarChart2 />
                </div>
                <div className="an-stat-info">
                  <p>Total Orders</p>
                  <h2>{(stats.total_orders || 0).toLocaleString('en-IN')}</h2>
                </div>
              </div>
              <span className="an-stat-tag">
                {ordersGrowth >= 0 ? '+' : ''}
                {ordersGrowth.toFixed(1)}%
              </span>
            </div>

            <div className="an-stat-card blue">
              <div className="an-stat-left">
                <div className="an-stat-icon">
                  <FiCheck />
                </div>
                <div className="an-stat-info">
                  <p>Completed</p>
                  <h2>{(stats.completed_orders || 0).toLocaleString('en-IN')}</h2>
                </div>
              </div>
              <span className="an-stat-tag">{stats.completion_rate || 0}% Rate</span>
            </div>

            <div className="an-stat-card orange">
              <div className="an-stat-left">
                <div className="an-stat-icon">
                  <FiClock />
                </div>
                <div className="an-stat-info">
                  <p>Pending</p>
                  <h2>{(stats.pending_orders || 0).toLocaleString('en-IN')}</h2>
                </div>
              </div>
              <span className="an-stat-tag">Active</span>
            </div>

            <div className="an-stat-card red">
              <div className="an-stat-left">
                <div className="an-stat-icon">
                  <FiX />
                </div>
                <div className="an-stat-info">
                  <p>Cancelled</p>
                  <h2>{(stats.cancelled_orders || 0).toLocaleString('en-IN')}</h2>
                </div>
              </div>
              <span className="an-stat-tag">{stats.cancellation_rate || 0}%</span>
            </div>
          </section>

          <section className="an-main-grid">
            <div className="an-card an-revenue-card">
              <div className="an-revenue-header">
                <div className="an-card-heading" style={{ marginBottom: 4 }}>
                  <div className="an-heading-icon an-heading-green">
                    <FiTrendingUp />
                  </div>
                  <h3>Revenue Analysis</h3>
                </div>
              </div>
              <p style={{ fontSize: 11.5, color: '#718096' }}>Net Sales Revenue</p>
              <div className="an-revenue-amount">
                <h2>{formatMoneyIN(netSales)}</h2>
                <span className="an-growth-badge">
                  {revenueGrowth >= 0 ? '+' : ''}
                  {revenueGrowth.toFixed(1)}%
                </span>
              </div>

              <div className="an-chart-nav">
                <span>
                  {allDaily.length === 0
                    ? 'Day 1 – 7'
                    : `Day ${windowStartIndex + 1} – ${endIdx} of ${allDaily.length}`}
                </span>
                <button
                  type="button"
                  disabled={windowStartIndex <= 0}
                  onClick={() => setWindowStartIndex(Math.max(0, windowStartIndex - 7))}
                >
                  ‹
                </button>
                <button
                  type="button"
                  disabled={windowStartIndex + 7 >= allDaily.length}
                  onClick={() =>
                    setWindowStartIndex(Math.min(allDaily.length - 1, windowStartIndex + 7))
                  }
                >
                  ›
                </button>
              </div>

              <div className="an-chart-area">
                {chartSlice.map((d, idx) => {
                  const rev = parseFloat(d.revenue) || 0;
                  const pct = Math.max(4, Math.round((rev / maxRevenue) * 100));
                  return (
                    <div key={idx} className="an-bar-col">
                      <div className="an-bar-tooltip">
                        <div>{d.formatted_date || d.day}</div>
                        <strong>{formatMoneyIN(rev)}</strong>
                        <div>{d.total_orders || 0} orders</div>
                      </div>
                      <div
                        className={`an-bar ${rev === 0 ? 'an-bar-empty' : ''}`}
                        style={{ height: `${pct}%` }}
                      />
                      <span className="an-bar-day">{d.day || '—'}</span>
                    </div>
                  );
                })}
              </div>
            </div>

            <div className="an-card">
              <div className="an-card-heading">
                <div className="an-heading-icon an-heading-green">
                  <FiBarChart2 />
                </div>
                <div>
                  <h3>Sales Summary</h3>
                  <p style={{ fontSize: 11, color: '#718096' }}>
                    {formatShortDate(startDate)} – {formatShortDate(endDate)}
                  </p>
                </div>
              </div>

              <div className="an-summary-row">
                <span>Total Sales</span>
                <strong>{formatMoneyIN(stats.total_sales || 0)}</strong>
              </div>
              <div className="an-summary-row">
                <span>Total Discount</span>
                <strong style={{ color: '#e77a14' }}>
                  - {formatMoneyIN(stats.total_discount || 0)}
                </strong>
              </div>
              <div className="an-summary-row">
                <span>Total Tax</span>
                <strong style={{ color: '#1675e5' }}>
                  + {formatMoneyIN(stats.total_tax || 0)}
                </strong>
              </div>

              <div className="an-net-sales-box">
                <span>Net Sales</span>
                <span>{formatMoneyIN(netSales)}</span>
              </div>
            </div>

            <div className="an-card">
              <div className="an-card-heading">
                <div className="an-heading-icon an-heading-purple">
                  <FiAward />
                </div>
                <div>
                  <h3>Product &amp; Category</h3>
                  <p style={{ fontSize: 11, color: '#718096' }}>Menu performance &amp; insights</p>
                </div>
              </div>

              <button
                type="button"
                className="an-insight-link"
                onClick={() => setActiveTab('productAnalysis')}
              >
                <span className="an-heading-icon an-heading-purple" style={{ width: 28, height: 28 }}>
                  <FiBox />
                </span>
                Product Sales Ranking
                <span style={{ marginLeft: 'auto' }}>›</span>
              </button>

              <button
                type="button"
                className="an-insight-link"
                onClick={() => setActiveTab('categoryAnalysis')}
              >
                <span className="an-heading-icon an-heading-purple" style={{ width: 28, height: 28 }}>
                  <FiFolder />
                </span>
                Category Revenue Share
                <span style={{ marginLeft: 'auto' }}>›</span>
              </button>

              <button
                type="button"
                className="an-view-analysis-btn"
                onClick={() => setActiveTab('productAnalysis')}
              >
                View Analysis <FiArrowRight />
              </button>
            </div>
          </section>

          <section className="an-bottom-grid">
            <div className="an-card">
              <div className="an-card-heading">
                <div className="an-heading-icon an-heading-blue">
                  <FiCreditCard />
                </div>
                <h3>Payment Method Breakdown</h3>
              </div>

              {paymentKeys.length === 0 ? (
                <div style={{ padding: 20, textAlign: 'center', color: '#94a3b8' }}>
                  No payment data recorded for selected range.
                </div>
              ) : (
                paymentKeys.map((k) => {
                  const amt = parseFloat(payments[k].total_amount) || 0;
                  const pct = totalPaymentAmt > 0 ? ((amt / totalPaymentAmt) * 100).toFixed(1) : '0.0';
                  return (
                    <div key={k} className="an-progress-item">
                      <div className="an-progress-info">
                        <span>
                          <strong>{k}</strong>{' '}
                          <span style={{ color: '#718096' }}>
                            ({payments[k].transaction_count || 0} orders)
                          </span>
                        </span>
                        <strong>{formatMoneyIN(amt)}</strong>
                        <strong style={{ color: '#0da64b' }}>{pct}%</strong>
                      </div>
                      <div className="an-progress-track">
                        <div className="an-progress-fill" style={{ width: `${pct}%` }} />
                      </div>
                    </div>
                  );
                })
              )}
            </div>

            <div className="an-card">
              <div className="an-card-heading">
                <div className="an-heading-icon an-heading-purple">
                  <FiShoppingBag />
                </div>
                <h3>Order Type Breakdown</h3>
              </div>

              {[
                {
                  label: 'Quick Sale / Takeaway',
                  icon: <FiShoppingBag />,
                  count: orderTypes.QuickSale?.order_count || 0,
                  rev: quickSaleRev,
                  blue: false,
                },
                {
                  label: 'Dine-In',
                  icon: <MdOutlineTableRestaurant />,
                  count: orderTypes.DineIn?.order_count || 0,
                  rev: dineInRev,
                  blue: true,
                },
              ].map((it) => {
                const pct = totalTypeRev > 0 ? ((it.rev / totalTypeRev) * 100).toFixed(1) : '0.0';
                return (
                  <div key={it.label} className="an-progress-item" style={{ marginBottom: 20 }}>
                    <div className="an-progress-info">
                      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                        {it.icon} <strong>{it.label}</strong>
                        <span style={{ color: '#718096' }}>({it.count} orders)</span>
                      </span>
                      <strong>{formatMoneyIN(it.rev)}</strong>
                      <strong style={{ color: it.blue ? '#2878ed' : '#0da64b' }}>{pct}%</strong>
                    </div>
                    <div className="an-progress-track">
                      <div
                        className={`an-progress-fill ${it.blue ? 'blue' : ''}`}
                        style={{ width: `${pct}%` }}
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          </section>
        </>
      )}

      {activeTab === 'productAnalysis' && (
        <RankingAnalysisView data={productData} isCategory={false} />
      )}

      {activeTab === 'categoryAnalysis' && (
        <RankingAnalysisView data={categoryData} isCategory />
      )}
    </div>
  );
}

function RankingAnalysisView({ data, isCategory }) {
  const sum = data?.summary || {};
  const nameKey = isCategory ? 'category_name' : 'product_name';
  const label = isCategory ? 'Category' : 'Product';
  const topHigh = data?.top_5_high_value || data?.top_5 || [];
  const topSold = data?.top_5_most_sold || [];
  const low5 = isCategory
    ? data?.low_5_categories || data?.low_5 || []
    : data?.low_5_products || data?.low_5 || [];

  return (
    <>
      <section className="an-stats-grid">
        <div className="an-stat-card green">
          <div className="an-stat-left">
            <div className="an-stat-icon">
              <FiAward />
            </div>
            <div className="an-stat-info">
              <p>Best Performer</p>
              <h2 style={{ fontSize: 18 }}>{sum.best_performer?.[nameKey] || '—'}</h2>
            </div>
          </div>
          <span className="an-stat-tag">
            {sum.best_performer?.total_sales
              ? formatMoneyIN(sum.best_performer.total_sales)
              : '—'}
          </span>
        </div>

        <div className="an-stat-card blue">
          <div className="an-stat-left">
            <div className="an-stat-icon">
              <FiBox />
            </div>
            <div className="an-stat-info">
              <p>Most Units Sold</p>
              <h2 style={{ fontSize: 18 }}>{sum.most_units_sold?.[nameKey] || '—'}</h2>
            </div>
          </div>
          <span className="an-stat-tag">
            {sum.most_units_sold?.total_units_sold
              ? `${sum.most_units_sold.total_units_sold} units`
              : '—'}
          </span>
        </div>

        <div className="an-stat-card orange">
          <div className="an-stat-left">
            <div className="an-stat-icon">
              <FiTrendingUp />
            </div>
            <div className="an-stat-info">
              <p>Top Sales Value</p>
              <h2 style={{ fontSize: 18 }}>{sum.top_sales_value?.[nameKey] || '—'}</h2>
            </div>
          </div>
          <span className="an-stat-tag">
            {sum.top_sales_value?.total_sales
              ? formatMoneyIN(sum.top_sales_value.total_sales)
              : '—'}
          </span>
        </div>

        <div className="an-stat-card red">
          <div className="an-stat-left">
            <div className="an-stat-icon">
              <FiX />
            </div>
            <div className="an-stat-info">
              <p>Attention Needed</p>
              <h2 style={{ fontSize: 18 }}>{sum.attention_needed?.[nameKey] || '—'}</h2>
            </div>
          </div>
          <span className="an-stat-tag">{sum.attention_needed?.reason || 'Low units'}</span>
        </div>
      </section>

      <section className="an-ranking-grid">
        <div className="an-card">
          <div className="an-card-heading">
            <div className="an-heading-icon an-heading-green">
              <FiTrendingUp />
            </div>
            <h3>Top 5 High-Value {label}s</h3>
          </div>
          {topHigh.length === 0 ? (
            <div style={{ color: '#94a3b8', padding: 14 }}>No data recorded for this period.</div>
          ) : (
            topHigh.slice(0, 5).map((it, idx) => (
              <div key={idx} className="an-summary-row">
                <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                  <span className="an-rank-badge">{idx + 1}</span>
                  <div>
                    <div style={{ fontWeight: 700 }}>{it[nameKey] || label}</div>
                    <div style={{ fontSize: 11, color: '#64748b' }}>
                      {it.total_units_sold || it.units_sold || 0} units sold
                    </div>
                  </div>
                </div>
                <strong>{formatMoneyIN(it.total_sales_value || it.sales_amount)}</strong>
              </div>
            ))
          )}
        </div>

        <div className="an-card">
          <div className="an-card-heading">
            <div className="an-heading-icon an-heading-blue">
              <FiBox />
            </div>
            <h3>Top 5 Most Sold {label}s</h3>
          </div>
          {topSold.length === 0 ? (
            <div style={{ color: '#94a3b8', padding: 14 }}>No data recorded for this period.</div>
          ) : (
            topSold.slice(0, 5).map((it, idx) => (
              <div key={idx} className="an-summary-row">
                <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                  <span className="an-rank-badge">{idx + 1}</span>
                  <div>
                    <div style={{ fontWeight: 700 }}>{it[nameKey] || label}</div>
                    <div style={{ fontSize: 11, color: '#64748b' }}>
                      {it.total_units_sold || it.units_sold || 0} units sold
                    </div>
                  </div>
                </div>
                <strong>{formatMoneyIN(it.total_sales_value || it.sales_amount)}</strong>
              </div>
            ))
          )}
        </div>

        <div className="an-card">
          <div className="an-card-heading">
            <div className="an-heading-icon an-heading-orange">
              <FiClock />
            </div>
            <h3>Low 5 Performing {label}s</h3>
          </div>
          {low5.length === 0 ? (
            <div style={{ color: '#10b981', padding: 14 }}>
              All items performing above threshold.
            </div>
          ) : (
            low5.slice(0, 5).map((it, idx) => (
              <div key={idx} className="an-summary-row">
                <div>
                  <div style={{ fontWeight: 600 }}>{it[nameKey] || label}</div>
                  <div style={{ fontSize: 11, color: '#dc2626' }}>
                    Only {it.total_units_sold || it.units_sold || 0} units sold
                  </div>
                </div>
                <strong>{formatMoneyIN(it.total_sales_value || it.sales_amount)}</strong>
              </div>
            ))
          )}
        </div>
      </section>
    </>
  );
}
