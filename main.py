import requests, csv, concurrent.futures, json
from requests.exceptions import RequestException
from selenium import webdriver
from bs4 import BeautifulSoup
from time import sleep, strftime
from selenium.webdriver.common.by import By
from selenium.webdriver.support.wait import WebDriverWait
from selenium.webdriver.support import expected_conditions as EC


def get_text_in_arr(arr):
    try:
        result = []
        for arr_value in arr:
            result.append(arr_value.text)
        return result
    except:
        return arr


def get_page(url, headers):
    try:
        response = requests.get(url, headers=headers)
        if response.status_code == 200:
            return response.text
        return response.status_code
    except RequestException:
        return "RequestException"


if __name__ == '__main__':
    csv_fields = ['名稱', '導演', '編劇', '主演', '類型', '地區', '語言', '上映', '時長', '異名', '豆瓣評分', '豆瓣人數',
              'IMDB評分', 'IMDB人數', '其他評分', '其他人數','封面']
    csv_name = "douban_movie.csv"
    with open(csv_name, 'w') as csvfile:
        csvwriter = csv.writer(csvfile)
        csvwriter.writerow(csv_fields)

        url = "https://movie.douban.com/explore"
        headers = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/108.0.0.0 Safari/537.36'}
        browser = webdriver.Chrome()
        sleep(3)
        browser.get(url)
        sleep(3)
        分類按鈕表 = browser.find_elements(By.CLASS_NAME, "base-selector-title")
        分類按鈕表[2].click()
        sleep(3)
        年代按鈕表 = browser.find_elements(By.CLASS_NAME, "tag-group-item")
        年代按鈕表[2].click()
        sleep(3)
        加載後的電影列表 = 加載中的電影列表 = browser.find_elements(
            By.XPATH,
            "//div[contains(@class, 'drc-subject-card movie')]"
        )
        加載更多 = browser.find_element(
            By.XPATH,
            "//button[contains(@class, 'drc-button button l default default blue secondary block')]"
        )
        加載更多.click()
        sleep(3)
        加載後的電影列表 = browser.find_elements(By.XPATH, "//div[contains(@class, 'drc-subject-card movie')]")
        while (len(加載後的電影列表) != len(加載中的電影列表)):
            加載中的電影列表 = 加載後的電影列表
            try:
                加載更多.click()
                wait = WebDriverWait(browser, 10)
                wait.until(EC.element_to_be_clickable((
                    By.XPATH,
                    "//button[contains(@class, 'drc-button button l default default blue secondary block')]"
                )))
            except:
                print("Error 總共" + str(len(加載後的電影列表)) + "部電影")

            加載後的電影列表 = browser.find_elements(By.XPATH, "//div[contains(@class, 'drc-subject-card movie')]")

        print("總共" + str(len(加載後的電影列表)) + "部電影")
        for content in 加載後的電影列表:
            try:
                parent_element = content.find_element(By.XPATH, "./..")
                movie_url = parent_element.get_attribute("href")
                html_text = get_page(movie_url, headers)
                soup = BeautifulSoup(html_text, "html.parser")
                電影詳情 = soup.find('div', id="info")
                名稱文本 = soup.find('span', property="v:itemreviewed")
                導演文本 = 電影詳情.find_all('a', rel="v:directedBy")
                編劇文本 = 電影詳情.find(lambda tag: tag.name == "span" and "编剧" in tag.text).find_all("a")
                主演文本 = 電影詳情.find_all("a", rel="v:starring")
                類型文本 = 電影詳情.find_all("span", property="v:genre")
                地區文本 = 電影詳情.find(
                    lambda tag: tag.name == "span" and "制片国家/地区:" in tag.text).next_sibling.string.strip()
                語言文本 = 電影詳情.find(
                    lambda tag: tag.name == "span" and "语言:" in tag.text).next_sibling.string.strip()
                上映文本 = 電影詳情.find_all("span", property="v:initialReleaseDate")
                時長文本 = 電影詳情.find("span", property="v:runtime")
                try:
                    異名文本 = 電影詳情.find(
                        lambda tag: tag.name == "span" and "又名:" in tag.text).next_sibling.string.strip()
                except:
                    print("異名文本無效")
                豆瓣評分 = soup.find('strong', class_="ll rating_num")
                豆瓣人數 = soup.find('span', property="v:votes")
                封面文本 = soup.find('img', rel="v:image")
                預告地址 = 0
                電影資料文本 = {
                    "名稱文本": 名稱文本.text,
                    "導演文本": get_text_in_arr(導演文本),
                    "編劇文本": get_text_in_arr(編劇文本),
                    "主演文本": get_text_in_arr(主演文本),
                    "類型文本": get_text_in_arr(類型文本),
                    "地區文本": get_text_in_arr(地區文本),
                    "語言文本": get_text_in_arr(語言文本),
                    "上映文本": get_text_in_arr(上映文本),
                    "時長文本": get_text_in_arr(時長文本),
                    "異名文本": get_text_in_arr(異名文本),
                    "評分文本": {
                        "豆瓣": {
                            "評分": get_text_in_arr(豆瓣評分),
                            "人數": get_text_in_arr(豆瓣人數)
                        },
                        "IMDB": {
                            "評分": "0",
                            "人數": "0"
                        },
                        "其他": {
                            "評分": "0",
                            "人數": "0"
                        }
                    },
                    "封面文本": ""
                }
                csvwriter.writerows(電影資料文本)
                print(電影資料文本)
            except Exception as e:
                print(e)



# list_of_dicts = response.json()
# print(type(response))
# print(type(list_of_dicts))
# for i in list_of_dicts:
#     print(i)


# csv_fields = ['名稱', '樓層', '地點', '樓齡', '實用面積', '實用呎價', '價錢', '房屋類型', '是否需要補地價',
#               '是否低水']
# csv_name = "美聯.csv"
# with open(csv_name, 'w') as csvfile:
#     csvwriter = csv.writer(csvfile)
#     csvwriter.writerow(csv_fields)
#
#     url = "https://www.midland.com.hk/zh-hk/list/buy"
#     headers = {
#         'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/108.0.0.0 Safari/537.36'}
#     browser = webdriver.Chrome()
#     sleep(3)
#     browser.get(url)
#     sleep(3)
#     排序按鈕 = browser.find_elements(By.XPATH, "//div[contains(@class, 'sc-1gi92s1-7 hcmeuK sc-c8n77o-0 iIhHES')]")
#     排序按鈕[0].click()
#     sleep(3)
#     排序表 = browser.find_elements(By.XPATH, "//button[contains(@data-gtm-value, '實用呎價(低至高)')]")
#     排序表[0].click()
#     sleep(3)
#     加載後的樓宇列表 = browser.find_elements(By.XPATH,
#                                              "//div[contains(@class, 'sc-AxiKw sc-1hk6y9-0 duYPvi sc-1vqbwuw-1 fiIfus')]")
#     print(加載後的樓宇列表)
#     for content in 加載後的樓宇列表:
#         print(content.text)
# html_text = 加載後的樓宇列表.page_source
# print(html_text)
# soup = BeautifulSoup(html_text, "html.parser")
# div框 = soup.find_all('div', class_="sc-AxiKw sc-1hk6y9-0 duYPvi sc-1vqbwuw-1 fiIfus")
# print(div框)
# movie_url = parent_element.get_attribute("href")
# html_text = get_page(movie_url, headers)
# soup = BeautifulSoup(html_text, "html.parser")
# 電影詳情 = soup.find('div', id="info")
# 名稱文本 = soup.find('span', property="v:itemreviewed")
# 導演文本 = 電影詳情.find_all('a', rel="v:directedBy")
# 編劇文本 = 電影詳情.find(lambda tag: tag.name == "span" and "编剧" in tag.text).find_all("a")
# 主演文本 = 電影詳情.find_all("a", rel="v:starring")
# 類型文本 = 電影詳情.find_all("span", property="v:genre")
# 地區文本 = 電影詳情.find(
#     lambda tag: tag.name == "span" and "制片国家/地区:" in tag.text).next_sibling.string.strip()
# 語言文本 = 電影詳情.find(
#     lambda tag: tag.name == "span" and "语言:" in tag.text).next_sibling.string.strip()
# 上映文本 = 電影詳情.find_all("span", property="v:initialReleaseDate")
# 時長文本 = 電影詳情.find("span", property="v:runtime")


if __name__ == '__main__':
    美聯()
# create muti thread and put diff 物業
# 年代按鈕表 = browser.find_elements(By.CLASS_NAME, "tag-group-item")
# 年代按鈕表[2].click()
# sleep(3)
# 加載後的電影列表 = 加載中的電影列表 = browser.find_elements(
#     By.XPATH,
#     "//div[contains(@class, 'drc-subject-card movie')]"
# )
# 加載更多 = browser.find_element(
#     By.XPATH,
#     "//button[contains(@class, 'drc-button button l default default blue secondary block')]"
# )
# 加載更多.click()
# sleep(3)
# 加載後的電影列表 = browser.find_elements(By.XPATH, "//div[contains(@class, 'drc-subject-card movie')]")
# while (len(加載後的電影列表) != len(加載中的電影列表)):
#     加載中的電影列表 = 加載後的電影列表
#     try:
#         加載更多.click()
#         wait = WebDriverWait(browser, 10)
#         wait.until(EC.element_to_be_clickable((
#             By.XPATH,
#             "//button[contains(@class, 'drc-button button l default default blue secondary block')]"
#         )))
#     except:
#         print("Error 總共" + str(len(加載後的電影列表)) + "部電影")
#
#     加載後的電影列表 = browser.find_elements(By.XPATH, "//div[contains(@class, 'drc-subject-card movie')]")
#
# print("總共" + str(len(加載後的電影列表)) + "部電影")
# for content in 加載後的電影列表:
#     try:
#         parent_element = content.find_element(By.XPATH, "./..")
#         movie_url = parent_element.get_attribute("href")
#         html_text = get_page(movie_url, headers)
#         soup = BeautifulSoup(html_text, "html.parser")
#         電影詳情 = soup.find('div', id="info")
#         名稱文本 = soup.find('span', property="v:itemreviewed")
#         導演文本 = 電影詳情.find_all('a', rel="v:directedBy")
#         編劇文本 = 電影詳情.find(lambda tag: tag.name == "span" and "编剧" in tag.text).find_all("a")
#         主演文本 = 電影詳情.find_all("a", rel="v:starring")
#         類型文本 = 電影詳情.find_all("span", property="v:genre")
#         地區文本 = 電影詳情.find(
#             lambda tag: tag.name == "span" and "制片国家/地区:" in tag.text).next_sibling.string.strip()
#         語言文本 = 電影詳情.find(
#             lambda tag: tag.name == "span" and "语言:" in tag.text).next_sibling.string.strip()
#         上映文本 = 電影詳情.find_all("span", property="v:initialReleaseDate")
#         時長文本 = 電影詳情.find("span", property="v:runtime")
#         try:
#             異名文本 = 電影詳情.find(
#                 lambda tag: tag.name == "span" and "又名:" in tag.text).next_sibling.string.strip()
#         except:
#             print("異名文本無效")
#         豆瓣評分 = soup.find('strong', class_="ll rating_num")
#         豆瓣人數 = soup.find('span', property="v:votes")
#         封面文本 = soup.find('img', rel="v:image")
#         預告地址 = 0
#         電影資料文本 = {
#             "名稱文本": 名稱文本.text,
#             "導演文本": get_text_in_arr(導演文本),
#             "編劇文本": get_text_in_arr(編劇文本),
#             "主演文本": get_text_in_arr(主演文本),
#             "類型文本": get_text_in_arr(類型文本),
#             "地區文本": get_text_in_arr(地區文本),
#             "語言文本": get_text_in_arr(語言文本),
#             "上映文本": get_text_in_arr(上映文本),
#             "時長文本": get_text_in_arr(時長文本),
#             "異名文本": get_text_in_arr(異名文本),
#             "評分文本": {
#                 "豆瓣": {
#                     "評分": get_text_in_arr(豆瓣評分),
#                     "人數": get_text_in_arr(豆瓣人數)
#                 },
#                 "IMDB": {
#                     "評分": "0",
#                     "人數": "0"
#                 },
#                 "其他": {
#                     "評分": "0",
#                     "人數": "0"
#                 }
#             },
#             "封面文本": ""
#         }
#         csvwriter.writerows(電影資料文本)
#         print(電影資料文本)
#     except Exception as e:
#         print(e)
