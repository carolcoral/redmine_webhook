class HolidayCache < ActiveRecord::Base
  validates :date, presence: true, uniqueness: true
  validates :holiday_type, presence: true, inclusion: { in: ['public_holiday', 'transfer_workday'] }
  validates :year, presence: true

  # 检查指定日期是否为节假日
  def self.holiday?(date)
    where(date: date, holiday_type: 'public_holiday').exists?
  end

  # 检查指定日期是否为调休工作日
  def self.transfer_workday?(date)
    where(date: date, holiday_type: 'transfer_workday').exists?
  end

  # 检查指定日期是否需要工作（考虑调休）
  def self.should_work?(date)
    # 如果是调休工作日，即使是周末也需要工作
    return true if transfer_workday?(date)

    # 如果是节假日，不需要工作
    return false if holiday?(date)

    # 检查是否为周末
    date.saturday? || date.sunday? ? false : true
  end

  # 获取或创建指定年份的节假日数据
  def self.fetch_and_cache(year)
    return nil unless year.present?

    require 'net/http'
    require 'json'
    require 'uri'

    url = URI.parse("https://unpkg.com/holiday-calendar@1.3.0/data/CN/#{year}.json")

    begin
      response = Net::HTTP.get_response(url)
      return nil unless response.code == '200'

      data = JSON.parse(response.body)

      # 清除该年份的旧数据
      where(year: year).delete_all

      # 缓存新数据
      ActiveRecord::Base.transaction do
        data['dates'].each do |date_info|
          create!(
            date: Date.parse(date_info['date']),
            name: date_info['name'],
            holiday_type: date_info['type'],
            year: year
          )
        end
      end

      Rails.logger.info "[TaskReminder] Successfully cached holiday data for year #{year}"
      true
    rescue => e
      Rails.logger.error "[TaskReminder] Failed to fetch holiday data for year #{year}: #{e.message}"
      false
    end
  end

  # 清理超过30天的旧数据（但保留当前年份的数据）
  def self.cleanup_old_cache
    current_year = Time.now.year
    where('created_at < ? AND year != ?', 30.days.ago, current_year).delete_all
  end
end
