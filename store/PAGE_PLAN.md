# План страницы: что говорим и что показываем

Рабочий черновик. `README.md`, `curseforge.md` и `shots/shots.json` не изменены. Когда всё решено: перенести текст туда, этот файл удалить.

## 1. Что не так сейчас

- Текст перечисляет части («frames, bars, bags»), как у любого UI. Не сказано, что внутри есть то, что обычно ставят отдельно.
- Скины, банк персонажей, рыбалка, очередь ремесла, осмотр, друзья, эмоции: либо одно слово, либо ничего.
- Скрины от 24 декабря, до скинов: весь HUD на них теперь выглядит иначе.
- На них персонаж 6 уровня: панели и сумки почти пустые, на полосах заклинаний «Preview» и знак вопроса, на роллы идёт льняная ткань.
- Окон (ремесло, карта, персонаж, книга заклинаний) нет ни одного.

## 2. Мысль страницы

Поставил один аддон, и большая часть обычного набора уже есть, в одном виде и без настройки связок. Любую часть можно выключить: вернётся
близзовская. Доказываем не словами, а списком и картинками. Чужие аддоны по имени в тексте не называем (вопрос 3).

## 3. Наши фишки

Сила: **A** главное, на скрин; **B** в текст, скрин если останется место; **C** строка в полном списке.

| | Фишка | Что именно | За чем обычно ставят отдельный аддон |
|---|---|---|---|
| A | Скины и шрифты | Old bronze, Simple; три набора шрифтов, любой с любым скином | темы и медиапаки |
| A | Раскладки баров | 5 готовых, плюс выдвижные ящики, исчезание, режим правки; заклинания и клавиши остаются | Bartender4, Dominos |
| A | Клик-каст | кнопки мыши, колесо и свои клавиши, с Shift / Ctrl / Alt; высший ранг сам; наборы для 4 лечащих классов; подсказка у фрейма | Clique, HealBot |
| A | Группа и рейд | колонка, ряд над барами, центр экрана; порядок по роли, группе, классу; наборы для лекаря, танка, урона | VuhDo, Grid2 |
| A | Сумки | категории, поиск `boe`, `epic+`, `ilvl>60`, `type:herb` | Baganator, Bagnon |
| A | Банк и персонажи | банк, сумки и золото всех персонажей отовсюду; в подсказке предмета сколько, у кого и где (сумки, банк, почта, аукцион) | BagSync, Altoholic |
| A | Сравнение вещей | лучше / хуже по каждому слоту под роль; то же в луте, роллах, наградах и окне персонажа | Pawn |
| A | Ремесло | все профессии в одном окне, очередь, список покупок у торговца и на аукционе | Skillet, часть Auctionator |
| A | Геймпад и хэндхелд | свои бары и кольца, окна с крестовины, клавиатура чата; размеры для монитора, ноутбука, хэндхелда | ConsolePort |
| B | Рыбалка | удочка надевается сама, оружие возвращается; кнопка на случай нападения | Better Fishing, Fishing Buddy |
| B | Напоминания о баффах | по классам: баффы, формы, яды, питомец, реагенты; клик накладывает | WeakAuras-наборы |
| B | Книга заклинаний | один список, чего нет на барах, старые ранги, «обновить бары» | ничего близкого не нашёл |
| B | Учитель | всё с ценами, что откроется позже, «выучить всё» | мелкие аддоны |
| B | Персонаж и осмотр | вещи по именам, замены из сумок, наборы; чужие вещи и таланты рядом со своими | Narcissus, ItemRack |
| B | Карта и задания | список и страница задания рядом с картой, ближайшее первым, `/way` | часть Questie, TomTom |
| B | Лут | лента добычи, карточки роллов, быстрый лут | XLoot и подобные |
| B | Неймплейты | цель выделена, угроза, касты, свои дебаффы | Plater |
| B | Счётчик урона | на данных игры, раскрывается в бою | Details! |
| B | Чат | короткие метки, упоминания, ссылки, копирование, история после reload | Prat, Chattynator |
| C | Продажа хлама и ремонт, почта, торговец одним списком | | Scrap, Postal, Leatrix Plus |
| C | Друзья, эмоции, облачка речи | | |
| C | Миникарта с лотком для кнопок, верхняя полоска, окно производительности | | MinimapButton |
| C | Полосы заклинаний, дыхание, боевой текст, баффы, подсказки, ястребы охотника | | Quartz, TipTac |
| C | Профили строкой: экспорт и импорт | | |
| C | Пресеты графики (эксперимент, по умолчанию выключены) | | |

Третий столбец: Questie, Baganator, Bagnon, Bartender4, Plater, Scrap, HealBot, Better Fishing, Chattynator, TomTom, Leatrix Plus, Auctionator, Details!,
WeakAuras, ItemRack и MinimapButton названы в подборках для Forever, которые я прочитал. Остальные имена из моих общих знаний, есть ли они на Forever, не проверял.

**Чего у нас нет, и писать об этом нельзя:** таймеры боссов, цены аукциона, база точек заданий (Questie), свои ауры, маршруты прокачки.
Предлагаю сказать это прямо, одной строкой. Клик-каст с геймпадом тоже не работает.

## 4. Текст

Один порядок на обеих страницах. На GitHub то же самое, плюс установка из zip, отчёты об ошибках, участие, лицензия.

1. Два предложения, что это. 2. Для какого клиента. 3. Главное с картинками. 4. Полный список (на GitHub сворачивается). 5. Геймпад.
6. Чего нет. 7. Начало и команды. 8. Ссылки.

Черновик (английский, для обеих страниц):

> **Shards UI replaces the interface of World of Warcraft, and includes much of what you would otherwise install one by one:** sorted bags,
> your other characters' banks, click casting, gear comparison, nameplates, a crafting queue, fishing and more. It all shares one look, and every part can be
> switched off: the game's own comes back.
>
> ### Choose how it looks
> Two skins: Old bronze, with worn metal around bars and buttons, and Simple, flat and plain. Three sets of fonts go with either.
>
> ### Arrange it your way
> Five action bar layouts, with drawers for what you rarely press. The party as a column or a row above your bars; the raid at the side or in the middle.
> Move any frame in Edit Mode. Your spells and key bindings carry over.
>
> ### Click casting
> Cast on a party member by clicking their frame: mouse buttons, the wheel or keys of your choice, with Shift, Ctrl and Alt. It uses your highest rank unless you
> pick one. Priests, druids, paladins and shamans start with a suggested set.
>
> ### Bags, banks and all your characters
> One window sorted by category, with search such as `boe`, `epic+` or `ilvl>60`. Look into your bank and your other characters' bags from anywhere. An item's
> tooltip says how many you have and who has them.
>
> ### Is it better than mine?
> Gear is compared with what you wear, slot by slot, for your class and role: in tooltips, loot, rolls, quest rewards and the character window.
>
> ### Professions
> All of them in one window. Queue what you want to make; the shopping list follows you to merchants and the Auction House.
>
> ### Small things that do themselves
> Cast Fishing and your best pole goes on; stop, and your weapons return. Junk is sold and gear repaired at merchants. Missing buffs, poisons and
> reagents show as icons: click one to cast it.
>
> ### What it doesn't do
> No boss timers, auction prices, quest database or custom auras. Addons for those can run beside it.

Полный список под ним: строка на модуль, из `Shards/Core/Catalogue.lua`.

Краткая строка CurseForge: *A full interface with skins, sorted bags, banks of all your characters, click casting, gear comparison, a crafting queue and
fishing built in. Mouse, gamepad or handheld. Turn off any part.*

## 5. Скрины

Предложенная галерея: `shots/next.json` (порядок, кадрирование, подписи). CurseForge получает её всю, README только отмеченные **R**.

| № | Кадр | Зачем |
|---|---|---|
| 1 **R** | группа в бою, Old bronze | первое впечатление |
| 2 **R** | два скина рядом, одно место | выбор вида |
| 3 **R** | пять раскладок баров | выбор раскладки |
| 4 **R** | страница клик-каста | что он есть и настраивается |
| 5 **R** | группа колонкой и рядом, рейд сбоку и в центре | композиции |
| 6 **R** | сумки и банк вдали от банка | |
| 7 | персонажи и их золото | |
| 8 **R** | сравнение предмета | |
| 9-11 **R** | хэндхелд: бой, сумки, чат | |
| 12 | геймпад на мониторе | |
| 13-14 **R** | ремесло; список покупок на аукционе | |
| 15-17 | персонаж, карта, книга заклинаний | переделанные окна |
| 18-20 | лут, неймплейты, рыбалка | |
| 21-23 | тихий экран, режим правки, настройки | «можно выключить» |

Снимаются ещё, но в галерею пока не поставлены: эмоции, учитель, торговец, почта, задание, осмотр, первая настройка, кольцо и колесо, рейд на 40.

Баннер: на нём нарисован старый плоский вид и только хэндхелд (вопрос 6).

## 6. Съёмка

Персонаж: высокий уровень, полные бары, вещи в сумках (одна лучше надетой), очередь в ремесле; до съёмки один раз зайти в банк.
Место: без игроков, спокойный фон, не двигаться между `/shots go` и `/shots skins`, иначе скины не совпадут.

**Десктоп** (Gamepad UI выключен)
1. `/shots go`: сам снимает всё, что не требует рук. Пара минут, не трогать.
2. `/shots skins`: перезагрузка, те же сцены в Simple. Ещё раз `/shots skins`: назад в Old bronze.
3. `/shots tour`: по очереди пишет, какое окно открыть, ждёт, даёт 8 секунд и снимает. `/shots skip`: дальше. `/shots stop`: хватит.
4. `/shots end`.

**Геймпад**: Gamepad UI включён, `/shards size monitor`; `/shots go`, закрыть чат кнопкой B, `/shots tour`, `/shots end`.

**Хэндхелд**: `/shards size handheld`, `/shards screen deck`; то же самое. В конце `/shards screen off`.

Потом `node scripts/store-art.js all next`: картинки лягут в `store/shots/next/`, README не меняется. Напишет, чего не хватает.
Кадрирование `alts`, `itemtip` и `clickcast` в `next.json` прикинуто на глаз, поправить по готовым снимкам.
Перед публикацией посмотреть каждый на чужие имена: почта, осмотр, чат, название сервера в списке золота.

## 7. Вопросы

1. **Персонаж.** Есть ли высокий уровень с полными барами, лучше лекарь (клик-каст)? Если нет, что снимаем вместо этого?
2. **Главное.** Список **A** верный? Что поднять, что убрать?
3. **Чужие аддоны.** Не называть (предлагаю), или писать «заменяет Bagnon, Clique...»?
4. **«What it doesn't do».** Оставляем?
5. **Сравнение с близзовским интерфейсом.** Нужен кадр «до / после»? Скрипт его не снимает: наш аддон на нём выключен.
6. **Баннер.** Перерисовать под новый вид, десктоп и хэндхелд вместе?
7. **Старое слово «calm».** Сейчас это главный слоган. Оставить его слоганом или поставить вперёд «всё уже внутри»?
8. **Выборка на GitHub.** Те же 11-12 картинок, или короче, со ссылкой на CurseForge?
9. **Когда.** Вместе с выходом версии со скинами? До неё описание обещало бы то, чего в 0.2.4 нет.
