require 'uri'
require 'net/http'
require 'json'

class HolidayService
  CACHE_KEY_PREFIX = 'holiday_data'
  CACHE_EXPIRY_DAYS = 30

  # 检查指定日期是否需要工作日提醒
  # 返回值：
  # - true: 需要提醒（工作日）
  # - false: 不需要提醒（节假日或周末）
  def self.should_remind?(date)
    return false if date.saturday? || date.sunday?

    # 检查是否为调休工作日（type=transfer_workday）
    if self.workday?(date)
      return true  # 调休工作日，即使周末也需要提醒
    end

    # 检查是否为节假日
    if self.holiday?(date)
      return false  # 节假日，不需要提醒
    end

    true  # 普通工作日
  end

  # 检查指定日期是否为节假日
  def self.holiday?(date)
    holiday_data = self.get_holiday_data(date.year)
    return false unless holiday_data

    date_str = date.strftime('%Y-%m-%d')
    holiday_data['dates']&.any? { |d| d['date'] == date_str && d['type'] == 'public_holiday' }
  end

  # 检查指定日期是否为调休工作日
  def self.workday?(date)
    holiday_data = self.get_holiday_data(date.year)
    return false unless holiday_data

    date_str = date.strftime('%Y-%m-%d')
    holiday_data['dates']&.any? { |d| d['date'] == date_str && d['type'] == 'transfer_workday' }
  end

  # 获取指定年份的节假日数据
  def self.get_holiday_data(year)
    cache_key = "#{CACHE_KEY_PREFIX}_#{year}"

    # 先从缓存中读取
    cached_data = Rails.cache.read(cache_key)
    return cached_data if cached_data

    # 从网络获取
    begin
      uri = URI.parse("https://unpkg.com/holiday-calendar@1.3.0/data/CN/#{year}.json")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true if uri.scheme == 'https'
      request = Net::HTTP::Get.new(uri.request_uri)
      response = http.request(request)

      if response.code == '200'
        data = JSON.parse(response.body)
        Rails.cache.write(cache_key, data, expires_in: CACHE_EXPIRY_DAYS.days)
        Rails.logger.info "[HolidayService] Successfully loaded holiday data for year #{year}"
        data
      else
        Rails.logger.warn "[HolidayService] Failed to fetch holiday data: HTTP #{response.code}"
        nil
      end
    rescue => e
      Rails.logger.error "[HolidayService] Error fetching holiday data: #{e.message}"
      nil
    end
  end

  # 清除节假日缓存
  def self.clear_cache
    Rails.cache.delete_matched("#{CACHE_KEY_PREFIX}_*")
    Rails.logger.info "[HolidayService] Cleared all holiday data cache"
  end
end
